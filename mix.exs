defmodule Hancho.MixProject do
  use Mix.Project

  # This revision of Jido Connect targets Jido 3.0.0-beta.3.
  @connect_ref "fe0005fb85cab575381f15b7adb9ee129b08da1c"
  @connect_repo "https://github.com/agentjido/jido_connect.git"

  def project do
    [
      app: :hancho,
      version: "2.0.0-dev",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Hancho.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.8.16"},
      {:jido, "== 3.0.0-beta.3", override: true},
      {:jido_harness,
       github: "agentjido/jido_harness", ref: "f810a4ca58e4aa8e783c309fc6a2721c6112f60d"},
      {:jido_realm,
       github: "agentjido/jido_realm", ref: "e99e5802644fe775ada851f06ab732fbf49d4feb"},
      {:jido_connect,
       git: @connect_repo, ref: @connect_ref, sparse: "apps/jido_connect", override: true},
      {:jido_connect_github,
       git: @connect_repo, ref: @connect_ref, sparse: "apps/jido_connect_github"},
      {:jido_connect_linear,
       git: @connect_repo, ref: @connect_ref, sparse: "apps/jido_connect_linear"},
      # Match the pinned Jido Connect override for Arbor MCP and Jidoka UI.
      {:jsv, "~> 0.28.0", override: true},
      {:req, "~> 0.7"},
      {:ash, "~> 3.38"},
      {:ash_sqlite, "~> 0.3.1"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:jidoka_ui,
       github: "agentjido/jidoka_ui", ref: "df6dffbe8479c424475898e285b3117e8059ca1c"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.3.1"},
      {:bandit, "~> 1.5"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ash.setup"],
      test: ["ash.setup --quiet", "test"],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end
