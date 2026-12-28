defmodule PhoenixPlaygroundDev do
  @moduledoc """
  Local LiveView editor for single-file Phoenix Playground scripts.

  Generated code runs with the permissions of the BEAM and updates the
  source file automatically.
  """

  alias PhoenixPlaygroundDev.{Editor, Preview, Source}

  @doc """
  Start a local editor for the given LiveView. Defaults to port 4055.

  The optional `:instructions` string adds project guidance to the built-in
  Codex instructions when each thread starts. The optional `:timeout` limits
  each Codex request, in milliseconds. Defaults to 300_000 (five minutes).
  """
  def start(options) do
    options =
      Keyword.validate!(options, [
        :live,
        port: 4055,
        open_browser: false,
        instructions: "",
        timeout: 300_000
      ])

    instructions = options[:instructions]

    unless is_binary(instructions) and String.valid?(instructions) do
      raise ArgumentError, "instructions: には UTF-8 の文字列を指定してください"
    end

    # The upper bound is the limit of Process.send_after/3.
    unless options[:timeout] in 1..4_294_967_295 do
      raise ArgumentError, "timeout: には正の整数をミリ秒で指定してください"
    end

    live = Keyword.fetch!(options, :live)
    live |> Source.new() |> Source.read()
    port = options[:port]
    router = build_router(live)
    Preview.attach()

    PhoenixPlayground.start(
      plug: router,
      port: port,
      ip: {127, 0, 0, 1},
      open_browser: options[:open_browser],
      live_reload: false,
      endpoint_options: [
        playground_dev_instructions: String.trim(instructions),
        playground_dev_timeout: options[:timeout],
        check_origin: ["http://127.0.0.1:#{port}", "http://localhost:#{port}"]
      ]
    )
  end

  # The actual LiveView is only known after Mix.install compiles the library.
  defp build_router(live) do
    routes =
      quote do
        use Phoenix.Router
        import Phoenix.LiveView.Router

        pipeline :browser do
          plug(:fetch_session)
          plug(:put_root_layout, html: {PhoenixPlayground.Layout, :root})
          plug(:put_secure_browser_headers)
        end

        scope "/" do
          pipe_through(:browser)

          live_session :editor, session: %{"live" => unquote(live)} do
            live("/", unquote(Editor))
          end

          live_session :preview, on_mount: unquote(Preview) do
            live("/preview", unquote(live))
          end
        end
      end

    {:module, router, _, _} =
      Module.create(PhoenixPlaygroundDev.Router, routes, Macro.Env.location(__ENV__))

    router
  end
end
