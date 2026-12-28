defmodule PhoenixPlaygroundDevTest do
  use ExUnit.Case
  alias PhoenixPlaygroundDev.Source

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
    assert {:error, _} = Source.apply_edit(source, @original, @original)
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
    {:ok, default} = PhoenixPlaygroundDev.Codex.start_link("")
    {:ok, custom} = PhoenixPlaygroundDev.Codex.start_link("スマホ向けにする")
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

  test "the editor and the selected LiveView render on separate routes" do
    no_halt = System.no_halt()
    on_exit(fn -> System.no_halt(no_halt) end)

    assert {:ok, _} =
             PhoenixPlaygroundDev.start(live: Sample.Card, port: 0, instructions: "  スマホ向けにする  ")

    assert PhoenixPlayground.Endpoint.config(:playground_dev_instructions) == "スマホ向けにする"

    render = fn path ->
      Plug.Test.conn(:get, path)
      |> PhoenixPlayground.Endpoint.call([])
      |> Map.fetch!(:resp_body)
    end

    assert render.("/") =~ ~s(id="open-panel")
    assert render.("/preview") =~ "<p>元</p>"
  end
end
