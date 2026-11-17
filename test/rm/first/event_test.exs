defmodule RM.FIRST.EventTest do
  use RM.DataCase

  alias RM.FIRST.Event
  alias RM.Local.EventSettings
  alias RM.Local.RegistrationSettings

  describe "from_ftc_events/3" do
    test "parses all events from the 2023 season" do
      region = Factory.insert(:region, code: "USFL")

      File.read!("test/fixture/api_events_full.json")
      |> Jason.decode!()
      |> Map.fetch!("events")
      |> Enum.map(&Event.from_ftc_events(&1, %{"USFL" => region}, %{}, %{}))
    end
  end

  describe "registration settings and window" do
    test "registration_enabled?/1 reflects the event setting" do
      assert Event.registration_enabled?(registration_event(true, 14))
      refute Event.registration_enabled?(registration_event(false, 14))
    end

    test "registration is open only when enabled and within its window" do
      for enabled <- [true, false],
          {days_until_event, opening_passed, deadline_passed} <- [
            {30, false, false},
            {14, true, false},
            {3, true, true}
          ] do
        event = registration_event(enabled, days_until_event)

        assert Event.registration_opening_passed?(event) == opening_passed
        assert Event.registration_deadline_passed?(event) == deadline_passed

        assert Event.registration_open?(event) ==
                 (enabled and opening_passed and not deadline_passed)
      end
    end

    test "opening and deadline use the event's local dates and timezone" do
      event = %Event{
        date_start: ~D[2026-03-16],
        date_timezone: "America/New_York",
        settings: %EventSettings{
          registration: %RegistrationSettings{
            enabled: true,
            open_days: 10,
            deadline_days: 7
          }
        }
      }

      opening = Event.registration_opens(event)
      deadline = Event.registration_deadline(event)

      assert DateTime.to_date(opening) == ~D[2026-03-06]
      assert DateTime.to_time(opening) == ~T[00:00:00.000001]
      assert opening.time_zone == "America/New_York"
      assert opening.utc_offset + opening.std_offset == -18_000

      assert DateTime.to_date(deadline) == ~D[2026-03-09]
      assert DateTime.to_time(deadline) == ~T[23:59:59.999999]
      assert deadline.time_zone == "America/New_York"
      assert deadline.utc_offset + deadline.std_offset == -14_400
    end
  end

  defp registration_event(enabled, days_until_event) do
    timezone = "America/New_York"
    today = timezone |> DateTime.now!() |> DateTime.to_date()

    %Event{
      date_start: Date.add(today, days_until_event),
      date_timezone: timezone,
      settings: %EventSettings{
        registration: %RegistrationSettings{
          enabled: enabled,
          open_days: 21,
          deadline_days: 7
        }
      }
    }
  end
end
