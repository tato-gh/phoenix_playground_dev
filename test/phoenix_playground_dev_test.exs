defmodule PhoenixPlaygroundDevTest do
  use ExUnit.Case
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias PhoenixPlaygroundDev.{Codex, Source}

  @endpoint PhoenixPlayground.Endpoint
  @moduletag :capture_log

  @original """
            defmodule Sample.Card do
              use Phoenix.LiveView
              def render(assigns), do: ~H"<p>元</p>"
            end
            """
            |> String.trim()
  @prefix "# 説明\nMix.install([])\ndefmodule Other do\nend\n\n"
  @suffix " # 注釈\nPhoenixPlaygroundDev.start(live: Sample.Card)\n"

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "ppdev-#{Base.url_encode64(:crypto.strong_rand_bytes(12))}.exs"
      )

    File.write!(path, @prefix <> @original <> @suffix, [:exclusive])

    on_exit(fn ->
      File.rm!(path)
      :code.purge(Sample.Card)
      :code.delete(Sample.Card)
    end)

    Code.compile_string(@original, path)
    %{source: Source.new(Sample.Card), path: path}
  end

  test "only the named LiveView is replaced and undo restores the exact file", %{
    source: source,
    path: path
  } do
    new = String.replace(@original, "元", "変更後")
    assert Source.read(source) == @original
    assert :ok = Source.apply_edit(source, @original, new)
    assert File.read!(path) == @prefix <> new <> @suffix
    assert {:error, reason} = Source.apply_edit(source, @original, @original)
    assert reason =~ "再起動"
    assert :ok = Source.apply_edit(source, new, @original)
    assert File.read!(path) == @prefix <> @original <> @suffix
  end

  test "wrong module, extra expressions and invalid code leave the file unchanged", %{
    source: source,
    path: path
  } do
    for code <- [
          "defmodule Other do end",
          @original <> "\n:extra",
          @original <> " # 追記",
          "defmodule Sample.Card do",
          String.replace(@original, "use Phoenix.LiveView", "missing_function()")
        ] do
      assert {:error, _} = Source.apply_edit(source, @original, code)
      assert File.read!(path) == @prefix <> @original <> @suffix
    end
  end

  test "extra guidance is appended without replacing the default instructions" do
    {:ok, default} = PhoenixPlaygroundDev.Codex.start_link("", 60_000)
    {:ok, custom} = PhoenixPlaygroundDev.Codex.start_link("スマホ向けにする", 60_000)
    base = :sys.get_state(default).instructions
    combined = :sys.get_state(custom).instructions
    assert String.starts_with?(combined, base)
    assert String.ends_with?(combined, "スマホ向けにする")
    refute base =~ "アプリ固有の追加指示"
  end

  test "invalid instructions are rejected before starting the endpoint" do
    for invalid <- [123, <<255>>] do
      assert_raise ArgumentError, ~r/instructions/, fn ->
        PhoenixPlaygroundDev.start(live: Sample.Card, instructions: invalid)
      end
    end
  end

  test "invalid timeouts are rejected before starting the endpoint" do
    for invalid <- [0, -1, 1.5, :infinity, 4_294_967_296] do
      assert_raise ArgumentError, ~r/timeout/, fn ->
        PhoenixPlaygroundDev.start(live: Sample.Card, timeout: invalid)
      end
    end
  end

  test "the editor and the selected LiveView render on separate routes" do
    start_editor(instructions: "  スマホ向けにする  ")
    assert @endpoint.config(:playground_dev_instructions) == "スマホ向けにする"
    assert html_response(get(build_conn(), "/"), 200) =~ ~s(id="open-panel")
    assert html_response(get(build_conn(), "/preview"), 200) =~ "<p>元</p>"
  end

  describe "Codex" do
    setup :fake_codex

    test "answers consecutive requests on one connection" do
      {:ok, codex} = Codex.start_link("", 60_000)
      assert ask(codex, answer("一つ目")) == {:ok, %{"message" => "一つ目", "code" => ""}}
      port = :sys.get_state(codex).port
      assert ask(codex, answer("二つ目")) == {:ok, %{"message" => "二つ目", "code" => ""}}
      assert :sys.get_state(codex).port == port
    end

    test "a failed turn keeps the connection" do
      {:ok, codex} = Codex.start_link("", 60_000)
      assert {:error, reason} = ask(codex, "fail")
      assert reason =~ "quota"
      assert :sys.get_state(codex).port
      assert {:ok, _} = ask(codex, answer("続き"))
    end

    test "reconnects after the process exits or returns malformed output" do
      {:ok, codex} = Codex.start_link("", 60_000)

      for {instruction, expected} <- [{"exit", "(3)"}, {"not json", ""}] do
        assert {:error, reason} = ask(codex, instruction)
        assert reason =~ expected
        assert reason =~ "次の送信で再接続します"
        assert %{port: nil, thread: nil, pending: nil} = :sys.get_state(codex)
        assert {:ok, %{"message" => "再開"}} = ask(codex, answer("再開"))
      end
    end

    test "reconnects after a timeout" do
      {:ok, codex} = Codex.start_link("", 60_000)
      Codex.ask(codex, %{instruction: "hang"})
      # Fire the timer message once the turn runs instead of waiting for it.
      send(codex, {:timeout, running_turn(codex).ref})
      assert_receive {:codex, {:error, reason}}, 5_000
      assert reason =~ "応答がありません"
      assert {:ok, %{"message" => "再開"}} = ask(codex, answer("再開"))
    end

    test "the timeout option limits a request from the editor" do
      start_editor(timeout: 2_000)
      {:ok, view, _} = live(build_conn(), "/")
      submit(view, "hang")
      assert eventually(view, "Codex の応答がありません")
    end

    test "a missing executable is reported" do
      System.put_env("PATH", "")
      {:ok, codex} = Codex.start_link("", 60_000)
      assert {:error, reason} = ask(codex, answer("届かない"))
      assert reason =~ "PATH"
    end
  end

  describe "editor" do
    setup [:fake_codex, :start_editor]

    test "a question is answered without changing the file", %{path: path} do
      {:ok, view, _} = live(build_conn(), "/")
      before = File.read!(path)
      submit(view, answer("数が増えます"))
      assert eventually(view, "Codex · 数が増えます")
      assert File.read!(path) == before
      refute has_element?(view, "button", "直前の変更を戻す")
    end

    test "an edit updates the file and the preview, and can be undone once", %{path: path} do
      {:ok, view, _} = live(build_conn(), "/")
      new = String.replace(@original, "元", "変更後")
      submit(view, answer("変えました", new))
      assert eventually(view, "Codex · 変えました")
      assert File.read!(path) == @prefix <> new <> @suffix
      assert has_element?(view, ~s(#preview[src="/preview?v=1"]))
      assert html_response(get(build_conn(), "/preview"), 200) =~ "変更後"

      view |> element("button", "直前の変更を戻す") |> render_click()
      assert File.read!(path) == @prefix <> @original <> @suffix
      assert has_element?(view, ~s(#preview[src="/preview?v=2"]))
      refute has_element?(view, "button", "直前の変更を戻す")
    end

    test "a rejected edit is shown and sent with the next request", %{path: path} do
      {:ok, view, _} = live(build_conn(), "/")
      submit(view, answer("変えました", "defmodule Other do end"))
      assert eventually(view, "変更を反映できませんでした")
      refute render(view) =~ "Codex · 変えました"
      assert File.read!(path) == @prefix <> @original <> @suffix

      submit(view, "last_error")
      assert eventually(view, "Codex · 変更を反映できませんでした")
      refute has_element?(view, "[role=alert]")
    end
  end

  describe "preview errors" do
    setup [:fake_codex, :start_editor]

    test "a page that fails to render is reported and can be undone", %{path: path} do
      {:ok, view, _} = live(build_conn(), "/")
      new = String.replace(@original, "<p>元</p>", "<p>{@missing}</p>")
      submit(view, answer("変えました", new))
      assert eventually(view, "Codex · 変えました")
      assert_raise KeyError, fn -> get(build_conn(), "/preview") end
      assert eventually(view, "プレビューでエラーが発生しました")
      assert render(view) =~ "missing"
      assert File.read!(path) == @prefix <> new <> @suffix

      submit(view, "last_error")
      assert eventually(view, "Codex · プレビューでエラーが発生しました")
      refute has_element?(view, "[role=alert]")

      view |> element("button", "直前の変更を戻す") |> render_click()
      assert html_response(get(build_conn(), "/preview"), 200) =~ "<p>元</p>"
    end

    test "errors in connected callbacks are reported" do
      Process.flag(:trap_exit, true)
      {:ok, view, _} = live(build_conn(), "/")

      new =
        String.replace(@original, "  def render", """
          def mount(_, _, socket) do
            if connected?(socket) and :persistent_term.get(:ppdev_mount, false), do: raise("mount失敗")
            {:ok, socket}
          end

          def handle_event("boom", _, _), do: raise("event失敗")
          def handle_event("exit", _, _), do: GenServer.call(:missing_server, :boom)
          def handle_info(:boom, _), do: raise("info失敗")
          def render\
        """)

      submit(view, answer("変えました", new))
      assert eventually(view, "Codex · 変えました")

      {:ok, preview, _} = live(build_conn(), "/preview")
      catch_exit(render_click(preview, "boom", %{}))
      assert eventually(view, "event失敗")

      {:ok, preview, _} = live(build_conn(), "/preview")
      catch_exit(render_click(preview, "exit", %{}))
      assert eventually(view, "missing_server")

      {:ok, preview, _} = live(build_conn(), "/preview")
      send(preview.pid, :boom)
      assert eventually(view, "info失敗")

      on_exit(fn -> :persistent_term.erase(:ppdev_mount) end)
      :persistent_term.put(:ppdev_mount, true)
      catch_exit(live(build_conn(), "/preview"))
      assert eventually(view, "mount失敗")
    end

    test "closing the preview is not an error" do
      Process.flag(:trap_exit, true)
      {:ok, view, _} = live(build_conn(), "/")
      {:ok, preview, _} = live(build_conn(), "/preview")
      ref = Process.monitor(preview.pid)
      GenServer.stop(preview.pid, {:shutdown, :closed})
      assert_receive {:DOWN, ^ref, _, _, _}
      Process.sleep(100)
      refute has_element?(view, "[role=alert]")
    end
  end

  # Puts a `codex` command backed by fake_codex.exs first in PATH.
  defp fake_codex(_) do
    dir =
      Path.join(System.tmp_dir!(), "ppdev-#{System.unique_integer([:positive])}-#{System.pid()}")

    File.mkdir!(dir)
    exe = Path.join(dir, "codex")
    script = Path.join(__DIR__, "fake_codex.exs")
    File.write!(exe, "#!/bin/sh\nexec elixir '#{script}'\n")
    File.chmod!(exe, 0o755)
    path = System.fetch_env!("PATH")
    System.put_env("PATH", dir <> ":" <> path)

    on_exit(fn ->
      System.put_env("PATH", path)
      File.rm_rf!(dir)
    end)
  end

  defp start_editor(options) do
    no_halt = System.no_halt()
    options = if is_list(options), do: options, else: []
    assert {:ok, _} = PhoenixPlaygroundDev.start([live: Sample.Card, port: 0] ++ options)

    on_exit(fn ->
      Supervisor.terminate_child(PhoenixPlayground.Application, PhoenixPlayground)
      Supervisor.delete_child(PhoenixPlayground.Application, PhoenixPlayground)

      for module <- [PhoenixPlaygroundDev.Router, PhoenixPlaygroundDev.Router.Helpers] do
        :code.purge(module)
        :code.delete(module)
      end

      System.no_halt(no_halt)
    end)
  end

  defp answer(message, code \\ ""), do: JSON.encode!(%{message: message, code: code})

  defp ask(codex, instruction) do
    Codex.ask(codex, %{instruction: instruction})
    assert_receive {:codex, result}, 10_000
    result
  end

  defp running_turn(codex, attempts \\ 100) do
    case :sys.get_state(codex).pending do
      %{turn: turn} = pending when is_binary(turn) ->
        pending

      _ when attempts > 0 ->
        Process.sleep(50)
        running_turn(codex, attempts - 1)
    end
  end

  defp submit(view, text), do: view |> form("form", %{text: text}) |> render_submit()

  # The answer arrives from another process.
  defp eventually(view, text, attempts \\ 100) do
    entries = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("aside p")
    texts = Enum.map(entries, &LazyHTML.text/1)

    cond do
      Enum.any?(texts, &(&1 =~ text)) ->
        true

      attempts == 0 ->
        flunk("#{text} が表示されません: #{inspect(texts)}")

      true ->
        Process.sleep(50)
        eventually(view, text, attempts - 1)
    end
  end
end
