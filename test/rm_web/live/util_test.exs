defmodule RMWeb.Live.UtilTest do
  use RM.DataCase, async: true

  alias Phoenix.Component
  alias Phoenix.LiveView.Lifecycle
  alias Phoenix.LiveView.Socket
  alias RM.Account.Admin
  alias RM.Account.Event
  alias RM.Account.League, as: UserLeague
  alias RM.Account.Region, as: UserRegion
  alias RM.Local.LeagueAssignment
  alias RMWeb.Live.Util

  describe "on_mount :check_season" do
    test "assigns a parsed season or nil when absent" do
      assert {:cont, socket} = Util.on_mount(:check_season, %{"season" => "2025"}, %{}, socket())
      assert socket.assigns.season == 2025

      assert {:cont, socket} = Util.on_mount(:check_season, %{}, %{}, socket(season: 2025))
      assert socket.assigns.season == nil
    end

    test "halts with a flash and redirect for invalid seasons" do
      for season <- ["", "2025abc", "abc"] do
        assert {:halt, socket} =
                 Util.on_mount(:check_season, %{"season" => season}, %{}, socket())

        assert_redirect(socket, "/", "Invalid season in the URL")
      end
    end
  end

  describe "on_mount :check_region" do
    test "assigns the matching region or nil when absent" do
      region = Factory.insert(:region)

      assert {:cont, socket} =
               Util.on_mount(:check_region, %{"region" => region.abbreviation}, %{}, socket())

      assert socket.assigns.region.id == region.id

      assert {:cont, socket} = Util.on_mount(:check_region, %{}, %{}, socket(region: region))
      assert socket.assigns.region == nil
    end

    test "halts with a flash and redirect when the region is missing" do
      assert {:halt, socket} =
               Util.on_mount(:check_region, %{"region" => "missing"}, %{}, socket())

      assert_redirect(socket, "/", "Region not found")
    end
  end

  describe "on_mount :check_league" do
    setup do
      region = Factory.insert(:region, current_season: 2025)
      %{region: region, socket: socket(region: region, season: 2025)}
    end

    test "assigns both matching leagues and preloads local settings", context do
      first = Factory.insert(:first_league, region: context.region, season: 2025, code: "MATCH")
      local = Factory.insert(:league, region: context.region, code: "MATCH")
      settings = Factory.insert(:league_settings, league: local)

      assert {:cont, socket} =
               Util.on_mount(:check_league, %{"league" => "MATCH"}, %{}, context.socket)

      assert socket.assigns.first_league.id == first.id
      assert socket.assigns.local_league.id == local.id
      assert socket.assigns.local_league.settings.id == settings.id
    end

    test "continues when only one league exists", context do
      first = Factory.insert(:first_league, region: context.region, season: 2025)
      local = Factory.insert(:league, region: context.region)

      assert {:cont, first_socket} =
               Util.on_mount(:check_league, %{"league" => first.code}, %{}, context.socket)

      assert first_socket.assigns.first_league.id == first.id
      assert first_socket.assigns.local_league == nil

      assert {:cont, local_socket} =
               Util.on_mount(:check_league, %{"league" => local.code}, %{}, context.socket)

      assert local_socket.assigns.first_league == nil
      assert local_socket.assigns.local_league.id == local.id
    end

    test "ignores leagues in another region or FIRST season", context do
      other_region = Factory.insert(:region)
      Factory.insert(:first_league, region: context.region, season: 2024, code: "OTHER")
      Factory.insert(:league, region: other_region, code: "OTHER")

      assert {:halt, socket} =
               Util.on_mount(:check_league, %{"league" => "OTHER"}, %{}, context.socket)

      assert_redirect(
        socket,
        "/s/2025/r/#{String.downcase(context.region.abbreviation)}",
        "League not found"
      )
    end

    test "assigns nil leagues when the parameter is absent", context do
      assert {:cont, socket} = Util.on_mount(:check_league, %{}, %{}, context.socket)
      assert socket.assigns.first_league == nil
      assert socket.assigns.local_league == nil
    end
  end

  describe "on_mount :preload_user" do
    test "loads the assigned user and associations" do
      user = Factory.insert(:user)
      admin = Repo.insert!(%Admin{user_id: user.id})

      assert {:cont, socket} = Util.on_mount(:preload_user, %{}, %{}, socket(current_user: user))
      assert socket.assigns.current_user.id == user.id
      assert socket.assigns.current_user.admin.id == admin.id
      assert Ecto.assoc_loaded?(socket.assigns.current_user.profile)
      assert Ecto.assoc_loaded?(socket.assigns.current_user.emails)
      assert Ecto.assoc_loaded?(socket.assigns.current_user.regions)
      assert Ecto.assoc_loaded?(socket.assigns.current_user.leagues)
      assert Ecto.assoc_loaded?(socket.assigns.current_user.teams)
      assert Ecto.assoc_loaded?(socket.assigns.current_user.event_assignments)
    end

    test "assigns nil when no user is present" do
      assert {:cont, socket} = Util.on_mount(:preload_user, %{}, %{}, socket())
      assert socket.assigns.current_user == nil
    end
  end

  describe "on_mount :require_admin" do
    test "continues for a user with an admin record" do
      user = Factory.build(:user, admin: %Admin{})
      socket = socket(current_user: user)
      assert {:cont, ^socket} = Util.on_mount(:require_admin, %{}, %{}, socket)
    end

    test "rejects anonymous users and users without an admin record" do
      for user <- [nil, Factory.build(:user, admin: nil)] do
        assert {:halt, socket} =
                 Util.on_mount(:require_admin, %{}, %{}, socket(current_user: user))

        assert_redirect(socket, "/", "You are not authorized to perform this action")
      end
    end
  end

  describe "on_mount :require_current_season" do
    test "continues for the region's current season" do
      region = Factory.build(:region, current_season: 2025)
      socket = socket(region: region, season: 2025)
      assert {:cont, ^socket} = Util.on_mount(:require_current_season, %{}, %{}, socket)
    end

    test "redirects an old season to the appropriate region or league page" do
      region = Factory.build(:region, abbreviation: "FL", current_season: 2025)
      first = Factory.build(:first_league, region: region, code: "FIRST")
      local = Factory.build(:league, region: region, code: "LOCAL")

      for {assigns, path} <- [
            {[], "/s/2024/r/fl"},
            {[first_league: first], "/s/2024/r/fl/l/first"},
            {[local_league: local, first_league: first], "/s/2024/r/fl/l/local"}
          ] do
        socket = socket([region: region, season: 2024] ++ assigns)
        assert {:halt, socket} = Util.on_mount(:require_current_season, %{}, %{}, socket)
        assert_redirect(socket, path, "This page is only available for the current season")
      end
    end
  end

  describe "on_mount :require_season" do
    test "continues when a season is assigned" do
      socket = socket(season: 2025)
      assert {:cont, ^socket} = Util.on_mount(:require_season, %{}, %{}, socket)
    end

    test "halts when a season is absent" do
      for assigns <- [[], [season: nil]] do
        assert {:halt, socket} = Util.on_mount(:require_season, %{}, %{}, socket(assigns))
        assert_redirect(socket, "/dashboard", "Invalid season in the URL")
      end
    end
  end

  describe "on_mount {:require, action, assign_key}" do
    test "continues when the current user is authorized for the assigned resource" do
      region = Factory.build(:region)
      user = Factory.build(:user, regions: [region])
      socket = socket(current_user: user, region: region)

      assert {:cont, ^socket} =
               Util.on_mount({:require, :team_update, :region}, %{}, %{}, socket)
    end

    test "halts with a flash and redirect when the current user is unauthorized" do
      region = Factory.build(:region)
      socket = socket(current_user: nil, region: region, season: 2025)

      assert {:halt, socket} =
               Util.on_mount({:require, :team_update, :region}, %{}, %{}, socket)

      assert_redirect(
        socket,
        "/s/2025/r/#{Phoenix.Param.to_param(region)}",
        "You are not authorized to perform this action"
      )
    end

    test "raises when the resource assign is missing" do
      assert_raise KeyError, fn ->
        Util.on_mount({:require, :team_update, :region}, %{}, %{}, socket())
      end
    end
  end

  describe "on_mount :setup_season" do
    test "assigns valid seasons without modifying the socket for absent or invalid values" do
      socket = socket(season: 2024)

      assert {:cont, result} = Util.on_mount(:setup_season, %{"season" => "2025"}, %{}, socket)
      assert result.assigns.season == 2025

      for params <- [%{}, %{"season" => ""}, %{"season" => "2025abc"}] do
        assert {:cont, ^socket} = Util.on_mount(:setup_season, params, %{}, socket)
      end
    end
  end

  describe "on_mount :setup_timezone" do
    test "canonicalizes client timezones and falls back to UTC" do
      for {params, expected} <- [
            {%{"timezone" => "America/New_York"}, "America/New_York"},
            {%{"timezone" => "US/Eastern"}, "America/New_York"},
            {%{"timezone" => "invalid/timezone"}, "Etc/UTC"},
            {%{}, "Etc/UTC"}
          ] do
        socket = %Socket{
          transport_pid: self(),
          private: %{live_temp: %{}, connect_params: params}
        }

        assert {:cont, socket} = Util.on_mount(:setup_timezone, %{}, %{}, socket)
        assert socket.assigns.timezone == expected
        assert Process.get(:client_timezone) == expected
      end
    end

    test "defaults to UTC on disconnected mount" do
      socket = %Socket{private: %{live_temp: %{}, connect_params: %{}}}
      assert {:cont, socket} = Util.on_mount(:setup_timezone, %{}, %{}, socket)
      assert socket.assigns.timezone == "Etc/UTC"
      assert Process.get(:client_timezone) == "Etc/UTC"
    end
  end

  describe "on_mount :setup_uri" do
    test "updates the parsed URI on each handle_params invocation" do
      socket = %Socket{
        router: RMWeb.Router,
        private: %{live_temp: %{}, lifecycle: %Lifecycle{}}
      }

      assert {:cont, socket} = Util.on_mount(:setup_uri, %{}, %{}, socket)
      assert {:cont, socket} = Lifecycle.handle_params(%{}, "https://example.com/a?x=1", socket)
      assert socket.assigns.lvu_uri == URI.parse("https://example.com/a?x=1")

      assert {:cont, socket} = Lifecycle.handle_params(%{}, "https://example.com/b?y=2", socket)
      assert socket.assigns.lvu_uri == URI.parse("https://example.com/b?y=2")
    end
  end

  describe "refresh_user/1" do
    test "reloads user associations and applies their existing sorting and filtering" do
      season = 2025

      user =
        Factory.insert(:user,
          emails: [
            Factory.build(:user_email, email: "z@example.com", confirmed_at: nil),
            Factory.build(:user_email, email: "b@example.com"),
            Factory.build(:user_email, email: "a@example.com")
          ]
        )

      admin = Repo.insert!(%Admin{user_id: user.id})

      region_b = Factory.insert(:region, name: "Region B", current_season: season)
      region_a = Factory.insert(:region, name: "Region A", current_season: season)
      Repo.insert!(%UserRegion{user_id: user.id, region_id: region_b.id})
      Repo.insert!(%UserRegion{user_id: user.id, region_id: region_a.id})

      league_b = Factory.insert(:league, name: "League B", region: region_b)
      league_a = Factory.insert(:league, name: "League A", region: region_a)

      Repo.insert!(%UserLeague{
        email: "user@example.com",
        user_id: user.id,
        league_id: league_b.id
      })

      Repo.insert!(%UserLeague{
        email: "user@example.com",
        user_id: user.id,
        league_id: league_a.id
      })

      current_team_b =
        Factory.insert(:team, region: region_a, season: season, number: 20)
        |> assign_to_league(league_a)

      current_team_a =
        Factory.insert(:team, region: region_a, season: season, number: 10)
        |> assign_to_league(league_a)

      old_team = Factory.insert(:team, region: region_a, season: season - 1, number: 5)

      Enum.each([current_team_b, current_team_a, old_team], fn team ->
        Factory.insert(:user_team, user: user, team: team)
      end)

      current_proposal = Factory.insert(:event_proposal, region: region_a, season: season)
      old_proposal = Factory.insert(:event_proposal, region: region_a, season: season - 1)

      current_assignment = insert_event_assignment(user, current_proposal)
      insert_event_assignment(user, old_proposal)

      refreshed_user =
        %Socket{}
        |> Component.assign(:current_user, user)
        |> Util.refresh_user()
        |> then(& &1.assigns.current_user)

      assert refreshed_user.id == user.id
      assert refreshed_user.admin.id == admin.id
      assert refreshed_user.profile.id == user.profile.id

      assert Enum.map(refreshed_user.emails, & &1.email) ==
               ["a@example.com", "b@example.com", "z@example.com"]

      assert Enum.map(refreshed_user.regions, & &1.name) == ["Region A", "Region B"]
      assert Enum.map(refreshed_user.leagues, & &1.name) == ["League A", "League B"]

      assert Enum.all?(refreshed_user.leagues, &Ecto.assoc_loaded?(&1.region))
      assert Enum.map(refreshed_user.teams, & &1.number) == [10, 20]
      assert Enum.all?(refreshed_user.teams, &Ecto.assoc_loaded?(&1.region))
      assert Enum.all?(refreshed_user.teams, &Ecto.assoc_loaded?(&1.league))

      [assignment] = refreshed_user.event_assignments
      assert assignment.id == current_assignment.id
      refute Ecto.assoc_loaded?(assignment.proposal)
    end

    test "leaves the socket unchanged when no user is assigned" do
      socket = %Socket{}

      assert Util.refresh_user(socket) == socket
    end
  end

  defp assign_to_league(team, league) do
    Repo.insert!(%LeagueAssignment{team_id: team.id, league_id: league.id})
    team
  end

  defp insert_event_assignment(user, proposal) do
    Event.create_changeset(proposal, %{email: "director@example.com"})
    |> Ecto.Changeset.put_change(:user_id, user.id)
    |> Repo.insert!()
  end

  defp socket(assigns \\ []) do
    Component.assign(%Socket{assigns: %{__changed__: %{}, flash: %{}}}, assigns)
  end

  defp assert_redirect(socket, path, message) do
    assert {:redirect, %{to: ^path, status: 302}} = socket.redirected
    assert Phoenix.Flash.get(socket.assigns.flash, :error) == message
  end
end
