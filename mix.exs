defmodule PhoenixPlaygroundDev.MixProject do
  use Mix.Project

  def project do
    [
      app: :phoenix_playground_dev,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: Path.wildcard("*.ex"),
      test_paths: ["."],
      test_pattern: "phoenix_playground_dev_test.exs",
      deps: [{:phoenix_playground, "~> 0.1.9"}]
    ]
  end

  def application, do: [extra_applications: [:logger, :crypto]]
end
