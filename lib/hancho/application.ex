defmodule Hancho.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    # Jido beta.3 uses safe term decoding for these persisted topology fields.
    # Load the fixed field atoms before restoration on a fresh OTP 29 VM.
    Enum.each(~w(agent_rev fmt identities), &String.to_atom/1)

    children = [
      HanchoWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:hancho, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Hancho.PubSub},
      Hancho.Repo,
      Hancho.Jido,
      HanchoWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Hancho.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    HanchoWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
