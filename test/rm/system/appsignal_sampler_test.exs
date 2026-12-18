defmodule RM.System.AppsignalSamplerTest do
  use ExUnit.Case, async: false

  alias RM.System.AppsignalSampler

  setup do
    previous_callback = Application.get_env(:appsignal, :custom_on_create_fun)
    Application.put_env(:appsignal, :custom_on_create_fun, &__MODULE__.record_span/1)
    :ok = :telemetry.detach(AppsignalSampler)

    on_exit(fn ->
      :ok = :telemetry.detach(AppsignalSampler)
      :ok = AppsignalSampler.attach()

      if previous_callback do
        Application.put_env(:appsignal, :custom_on_create_fun, previous_callback)
      else
        Application.delete_env(:appsignal, :custom_on_create_fun)
      end
    end)

    :ok
  end

  def record_span(_span), do: Process.put(:sampled_spans, Process.get(:sampled_spans, 0) + 1)

  test "samples the configured view and its components while leaving other views unchanged" do
    :ok = AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 0})

    emit([:phoenix, :live_view, :handle_event], RMWeb.TeamLive.Show)
    emit([:phoenix, :live_component, :update], RMWeb.TeamLive.Show)
    emit([:phoenix, :live_view, :handle_event], RMWeb.EventLive.Index)
    emit([:phoenix, :live_component, :handle_event], RMWeb.EventLive.Index)

    assert Process.get(:sampled_spans) == 2
  end

  test "retains approximately the configured percentage of events" do
    :ok = AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 10})
    :rand.seed(:exsss, {1, 2, 3})

    for _ <- 1..3_000 do
      emit([:phoenix, :live_view, :handle_event], RMWeb.TeamLive.Show)
    end

    assert Process.get(:sampled_spans, 0) in 240..360
  end

  test "pairs nested sampled and unsampled events and cleans up on exceptions" do
    :ok = AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 0})
    outer = %{socket: %{view: RMWeb.EventLive.Index}, event: "outer", params: %{}}
    inner = %{socket: %{view: RMWeb.TeamLive.Show}, event: "inner", params: %{}}

    :telemetry.span([:phoenix, :live_view, :handle_event], outer, fn ->
      assert length(tracked_contexts()) == 1

      :telemetry.span([:phoenix, :live_view, :handle_event], inner, fn ->
        assert length(tracked_contexts()) == 2
        {:ok, inner}
      end)

      assert length(tracked_contexts()) == 1
      {:ok, outer}
    end)

    assert tracked_contexts() == []

    assert_raise RuntimeError, "unsampled exception", fn ->
      :telemetry.span([:phoenix, :live_view, :handle_event], inner, fn ->
        raise "unsampled exception"
      end)
    end

    assert tracked_contexts() == []
    assert Process.get(:sampled_spans) == 2
    Appsignal.Tracer.delete(self())

    assert_raise RuntimeError, "test exception", fn ->
      :telemetry.span([:phoenix, :live_view, :handle_event], outer, fn ->
        raise "test exception"
      end)
    end

    assert tracked_contexts() == []
    assert Process.get(:sampled_spans) == 3
    Appsignal.Tracer.delete(self())
  end

  test "reconstructs native error spans with the original start time and metadata" do
    :ok = AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 0})
    test_pid = self()
    tracer = spawn_link(fn -> forward_traces(test_pid) end)

    traced_functions = [
      {Appsignal.Tracer, :create_span, 3},
      {Appsignal.Span, :set_name, 2},
      {Appsignal.Span, :set_sample_data, 3},
      {Appsignal.Span, :add_error, 4}
    ]

    for function <- traced_functions, do: :erlang.trace_pattern(function, true, [:local])
    :erlang.trace(self(), true, [:call, {:tracer, tracer}])

    try do
      for {kind, expected_name} <- [
            {:live_view, "RMWeb.TeamLive.Show#handle_event (save)"},
            {:live_component, "ExampleComponent#handle_event (save)"}
          ] do
        params = %{"id" => "123"}
        session = %{"locale" => "en"}

        metadata = %{
          socket: %{view: RMWeb.TeamLive.Show},
          component: ExampleComponent,
          event: "save",
          params: params,
          session: session
        }

        assert_raise RuntimeError, "failure", fn ->
          :telemetry.span([:phoenix, kind, :handle_event], metadata, fn ->
            [{_, {:unsampled, start_time}}] = tracked_contexts()
            Process.put(:original_start_time, start_time)
            raise "failure"
          end)
        end

        start_time = Process.get(:original_start_time)

        assert_receive {:trace, ^test_pid, :call,
                        {Appsignal.Tracer, :create_span,
                         ["live_view", nil, [start_time: ^start_time]]}}

        assert_receive {:trace, ^test_pid, :call,
                        {Appsignal.Span, :set_name, [nil, ^expected_name]}}

        assert_receive {:trace, ^test_pid, :call,
                        {Appsignal.Span, :set_sample_data, [nil, "params", ^params]}}

        if kind == :live_view do
          assert_receive {:trace, ^test_pid, :call,
                          {Appsignal.Span, :set_sample_data, [nil, "session_data", ^session]}}
        end

        assert_receive {:trace, ^test_pid, :call,
                        {Appsignal.Span, :add_error,
                         [nil, :error, %RuntimeError{message: "failure"}, stacktrace]}}

        assert is_list(stacktrace)
        assert tracked_contexts() == []
        Appsignal.Tracer.delete(self())
      end
    after
      :erlang.trace(self(), false, [:call])
      for function <- traced_functions, do: :erlang.trace_pattern(function, false, [:local])
      send(tracer, :stop)
      Appsignal.Tracer.delete(self())
    end
  end

  test "reports a nested exception once when it propagates to a sampled event" do
    :ok = AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 0})
    outer = %{socket: %{view: RMWeb.EventLive.Index}, event: "outer", params: %{}}
    inner = %{socket: %{view: RMWeb.TeamLive.Show}, event: "inner", params: %{}}

    assert_raise RuntimeError, "nested failure", fn ->
      :telemetry.span([:phoenix, :live_view, :handle_event], outer, fn ->
        :telemetry.span([:phoenix, :live_view, :handle_event], inner, fn ->
          raise "nested failure"
        end)

        {:ok, outer}
      end)
    end

    assert Process.get(:sampled_spans) == 2
    assert tracked_contexts() == []
    Appsignal.Tracer.delete(self())
  end

  test "rejects invalid rates before attaching" do
    assert_raise ArgumentError, fn -> AppsignalSampler.attach(%{RMWeb.TeamLive.Show => 101}) end
    :ok = AppsignalSampler.attach(%{})
  end

  defp emit(event, view) do
    metadata = %{socket: %{view: view}, component: ExampleComponent, event: "test", params: %{}}
    :telemetry.span(event, metadata, fn -> {:ok, metadata} end)
  end

  defp tracked_contexts do
    Process.get()
    |> Enum.filter(fn
      {{AppsignalSampler, _context}, _state} -> true
      _ -> false
    end)
  end

  defp forward_traces(test_pid) do
    receive do
      :stop ->
        :ok

      trace ->
        send(test_pid, trace)
        forward_traces(test_pid)
    end
  end
end
