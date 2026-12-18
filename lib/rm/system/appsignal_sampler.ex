defmodule RM.System.AppsignalSampler do
  @moduledoc """
  Samples AppSignal LiveView and LiveComponent telemetry per owning LiveView.

  Rates are percentages configured under `:rm, RM.System.AppsignalSampler`.
  Each event is sampled independently; unlisted views are fully sampled.
  Unsampled successful events are not reported, but exceptions create an
  AppSignal trace using their original start time and metadata. Instrumentation
  from before an unsampled exception cannot be recovered. Reported throughput
  is not adjusted for sampling.
  """

  alias Appsignal.Phoenix.LiveView, as: AppsignalLiveView

  @events [
    [:phoenix, :live_view, :mount],
    [:phoenix, :live_view, :handle_params],
    [:phoenix, :live_view, :handle_event],
    [:phoenix, :live_view, :render],
    [:phoenix, :live_component, :handle_event],
    [:phoenix, :live_component, :update]
  ]

  def attach do
    Application.get_env(:rm, __MODULE__, [])
    |> Keyword.get(:rates, %{})
    |> attach()
  end

  def attach(rates) when is_map(rates) do
    Enum.each(rates, fn
      {view, percent} when is_atom(view) and is_integer(percent) and percent in 0..100 ->
        :ok

      invalid ->
        raise ArgumentError, "invalid LiveView sampling rate: #{inspect(invalid)}"
    end)

    events = for event <- @events, phase <- [:start, :stop, :exception], do: event ++ [phase]
    :telemetry.attach_many(__MODULE__, events, &__MODULE__.handle_event/4, rates)
  end

  def handle_event([:phoenix, _kind, _action, :start] = event, measurements, metadata, rates) do
    percent = Map.get(rates, metadata.socket.view, 100)
    sampled? = :rand.uniform(100) <= percent

    Process.put(
      {__MODULE__, metadata.telemetry_span_context},
      if(sampled?, do: :sampled, else: {:unsampled, measurements.system_time})
    )

    if sampled? do
      start_span(event, measurements, metadata)
    end

    :ok
  end

  def handle_event([:phoenix, kind, action, phase] = event, measurements, metadata, _rates)
      when phase in [:stop, :exception] do
    case {phase, Process.delete({__MODULE__, metadata.telemetry_span_context})} do
      {:stop, :sampled} ->
        AppsignalLiveView.handle_event_stop(event, measurements, metadata, nil)

      {:exception, :sampled} ->
        AppsignalLiveView.handle_event_exception(event, measurements, metadata, nil)

      {:exception, {:unsampled, start_time}} ->
        start_event = [:phoenix, kind, action, :start]
        start_span(start_event, %{system_time: start_time}, metadata)
        AppsignalLiveView.handle_event_exception(event, measurements, metadata, nil)

      _ ->
        :ok
    end

    :ok
  end

  defp start_span([:phoenix, :live_view, _action, :start] = event, measurements, metadata) do
    AppsignalLiveView.handle_live_view_event_start(event, measurements, metadata, nil)
  end

  defp start_span([:phoenix, :live_component, _action, :start] = event, measurements, metadata) do
    AppsignalLiveView.handle_live_component_event_start(event, measurements, metadata, nil)
  end
end
