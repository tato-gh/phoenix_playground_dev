defmodule PhoenixPlaygroundDev.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/tato-gh/phoenix_playground_dev"

  def project do
    [
      app: :phoenix_playground_dev,
      version: @version,
      elixir: "~> 1.18",
      deps: deps(),
      test_ignore_filters: ["test/fake_codex.exs"],
      description:
        "Edit single-file Phoenix Playground LiveViews in the browser with Codex. Unofficial, for local use.",
      package: [
        licenses: ["Apache-2.0"],
        links: %{
          "GitHub" => @source_url,
          "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"
        }
      ],
      source_url: @source_url,
      docs: [
        main: "readme",
        source_ref: "v#{@version}",
        extras: ["README.md", "CHANGELOG.md", "LICENSE"]
      ]
    ]
  end

  def application, do: [extra_applications: [:logger, :crypto]]

  defp deps do
    [
      # Relies on its layout, PubSub name and endpoint internals.
      {:phoenix_playground, "== 0.1.9"},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false}
    ]
  end
end
