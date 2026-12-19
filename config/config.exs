# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :hancho,
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :hancho, HanchoWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: HanchoWeb.ErrorHTML, json: HanchoWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Hancho.PubSub,
  live_view: [signing_salt: "JnfmzXUL"]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

config :ash, default_string_length_count: :codepoints

config :hancho,
  ash_domains: [Hancho.Projects, Hancho.Work, Hancho.Execution, Hancho.Flows],
  ecto_repos: [Hancho.Repo],
  run_journal: Hancho.Adapters.AshJournal,
  work_source: Hancho.Adapters.Sources,
  work_executor: Hancho.Adapters.SampleExecutor,
  outcome_sink: Hancho.Adapters.FileOutcome

source_http_options = [receive_timeout: 6_000, connect_options: [timeout: 4_000], retry: false]
config :jido_connect_github, github_req_options: source_http_options
config :jido_connect_linear, linear_req_options: source_http_options

import_config "#{config_env()}.exs"
