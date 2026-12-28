defmodule PhoenixPlaygroundDev.Preview do
  @moduledoc false
  # Reports runtime errors of the previewed LiveView to the open editors.
  import Phoenix.LiveView, only: [connected?: 1]

  @topic "phoenix_playground_dev:preview"
  @max_length 2000

  def subscribe, do: Phoenix.PubSub.subscribe(PhoenixPlayground.PubSub, @topic)

  # The first, static render runs inside the HTTP request.
  def attach do
    :telemetry.attach(
      __MODULE__,
      [:phoenix, :router_dispatch, :exception],
      &__MODULE__.handle_exception/4,
      nil
    )
  end

  def handle_exception(_, _, %{route: "/preview"} = meta, _) do
    case meta do
      %{reason: %Plug.Conn.WrapperError{} = e} -> report(e.kind, e.reason, e.stack)
      %{kind: kind, reason: reason, stacktrace: stack} -> report(kind, reason, stack)
    end
  end

  def handle_exception(_, _, _, _), do: :ok

  # Once connected, every callback runs in the LiveView process, so its exit
  # reason also covers handle_info/2, which has no telemetry event.
  def on_mount(:default, _, _, socket) do
    if connected?(socket), do: watch(self())
    {:cont, socket}
  end

  defp watch(view) do
    ready = make_ref()

    spawn(fn ->
      monitor = Process.monitor(view)
      send(view, ready)

      receive do
        {:DOWN, ^monitor, _, _, reason} when reason in [:normal, :shutdown] -> :ok
        {:DOWN, ^monitor, _, _, {:shutdown, _}} -> :ok
        {:DOWN, ^monitor, _, _, {reason, [_ | _] = stack}} -> report(:error, reason, stack)
        # Exits, such as a failed GenServer.call/3, have no stacktrace.
        {:DOWN, ^monitor, _, _, reason} -> report(:exit, reason, [])
      end
    end)

    # Wait for the monitor, or an error in mount/3 could be missed.
    receive do
      ^ready -> :ok
    end
  end

  defp report(kind, reason, stack) do
    message = kind |> Exception.format_banner(reason, stack) |> String.slice(0, @max_length)
    Phoenix.PubSub.broadcast(PhoenixPlayground.PubSub, @topic, {:preview_error, message})
  end
end
