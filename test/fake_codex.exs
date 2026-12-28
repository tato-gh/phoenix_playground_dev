# Stand-in for `codex app-server`. It echoes the instruction as the answer,
# except for the "exit", "hang", "fail" and "last_error" instructions.
defmodule FakeCodex do
  def loop(thread \\ nil) do
    case read() do
      nil ->
        :ok

      %{"method" => "initialize", "id" => id} ->
        write(%{id: id, result: %{}})
        loop(thread)

      %{"method" => "thread/start", "id" => id, "params" => %{"sandbox" => "read-only"}} ->
        thread = "thread-#{System.pid()}"
        write(%{id: id, result: %{thread: %{id: thread}}})
        loop(thread)

      %{"method" => "turn/start", "id" => id, "params" => %{"threadId" => ^thread} = params} ->
        write(%{id: id, result: %{turn: %{id: "turn-#{id}"}}})
        [%{"text" => text}] = params["input"]
        turn(JSON.decode!(text), "turn-#{id}")
        loop(thread)

      %{"method" => "initialized"} ->
        loop(thread)
    end
  end

  defp turn(%{"instruction" => "exit"}, _), do: System.halt(3)
  defp turn(%{"instruction" => "hang"}, _), do: :ok

  defp turn(%{"instruction" => "fail"}, id), do: complete(id, "failed", %{message: "quota"})

  defp turn(%{"instruction" => "last_error"} = request, id),
    do: answer(id, JSON.encode!(%{message: request["last_error"] || "なし", code: ""}))

  defp turn(%{"instruction" => text}, id), do: answer(id, text)

  defp answer(id, text) do
    # Requests from the server must be declined, or the real one would wait forever.
    write(%{id: "approval", method: "item/commandExecution/requestApproval", params: %{}})
    %{"id" => "approval", "error" => _} = read()

    # Messages of other turns must be ignored.
    item("other", "無関係")
    item(id, text)
    complete(id, "completed", nil)
  end

  defp item(turn, text) do
    write(%{
      method: "item/completed",
      params: %{turnId: turn, item: %{type: "agentMessage", text: text}}
    })
  end

  defp complete(id, status, error) do
    write(%{
      method: "turn/completed",
      params: %{turn: %{id: id, status: status, error: error}}
    })
  end

  defp read do
    case IO.binread(:stdio, :line) do
      line when is_binary(line) -> JSON.decode!(line)
      _ -> nil
    end
  end

  defp write(data), do: IO.binwrite(:stdio, [JSON.encode!(data), "\n"])
end

# Lines are raw UTF-8 bytes.
:io.setopts(:standard_io, encoding: :latin1)
FakeCodex.loop()
