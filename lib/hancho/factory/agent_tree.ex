defmodule Hancho.Factory.AgentTree do
  @moduledoc false

  alias Hancho.Agents.{Coordinator, Foreman, Project}
  alias Jido.AgentServer

  @instance Hancho.Jido
  @root_id "hancho"

  # Keep the original topology addresses for existing Demo agent state.
  @demo_id @root_id <> "/$topology/demo/1/initial"

  def call(Coordinator, signal) do
    with {:ok, pid} <- ensure_agent(@root_id, Coordinator), do: turn(pid, signal)
  end

  def call(project, role, signal) when role in [Project, Foreman] do
    with {:ok, project_id} <- ensure_project(project),
         {:ok, pid} <- member(project_id, role) do
      turn(pid, signal)
    end
  end

  defp ensure_project("demo") do
    with {:ok, _} <- ensure_agent(@root_id, Coordinator), do: {:ok, @demo_id}
  end

  defp ensure_project(slug) do
    id = "hancho-project:" <> slug
    with {:ok, _} <- ensure_agent(id, Project), do: {:ok, id}
  end

  defp ensure_agent(id, module) do
    :global.trans(
      {{__MODULE__, id}, self()},
      fn ->
        case Jido.whereis_agent(@instance, id) do
          pid when is_pid(pid) -> ready(pid)
          nil -> activate_or_start(id, module)
        end
      end,
      [node()]
    )
  end

  defp activate_or_start(id, module) do
    with {:ok, address} <- Jido.agent_address(@instance, id) do
      case Jido.activate_agent(@instance, address) do
        {:error, :not_found} ->
          with {:ok, pid} <- Jido.start_agent(@instance, module, id: id), do: ready(pid)

        {:ok, pid} ->
          ready(pid)

        error ->
          error
      end
    end
  end

  defp ready(pid) do
    with :ok <- AgentServer.await_ready(pid), do: {:ok, pid}
  end

  defp member(project_id, Project), do: lookup(project_id)
  defp member(project_id, Foreman), do: lookup(project_id <> "/$topology/foreman/1/initial")

  defp lookup(id) do
    case Jido.whereis_agent(@instance, id) do
      pid when is_pid(pid) -> ready(pid)
      nil -> {:error, :role_unavailable}
    end
  end

  defp turn(pid, signal) do
    case AgentServer.call(pid, signal, 15_000) do
      {:ok, %{status: :committed, reply: nil}} -> :ok
      {:ok, %{status: :committed, reply: %{data: data}}} -> {:ok, data}
      {:ok, %{error: %{details: %{reason: reason}}}} -> {:error, reason}
      {:ok, %{status: status, error: error}} -> {:error, error || status}
      {:error, _reason} = error -> error
    end
  end
end
