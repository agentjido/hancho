defmodule Hancho.Adapters.Sources do
  @moduledoc "Lists a project's configured sources and routes lookups by source-qualified ID."
  @behaviour Hancho.Ports.WorkSource

  alias Hancho.Adapters.{SampleSource, Sources}
  alias Hancho.Projects
  alias Sources.{Beadwork, GitHub, Linear}

  @adapters %{"github" => GitHub, "linear" => Linear, "beadwork" => Beadwork}

  @impl true
  def list(project) do
    with {:ok, sources} <- Projects.work_sources(project) do
      {orders, failures} =
        sources
        |> Enum.sort()
        |> Enum.reduce({[], []}, fn {provider, location}, {orders, failures} ->
          case list_source(project, provider, location) do
            {:ok, items} -> {orders ++ items, failures}
            {:error, reason} -> {orders, failures ++ [{provider, reason}]}
          end
        end)

      case failures do
        [] -> {:ok, orders}
        failures -> {:partial, orders, failures}
      end
    end
  end

  @impl true
  def fetch(project, id) do
    provider =
      case String.split(id, ":", parts: 2) do
        [provider, _] -> provider
        [_] -> "sample"
      end

    with {:ok, sources} <- Projects.work_sources(project),
         {:ok, location} <- Map.fetch(sources, provider) do
      fetch_source(project, provider, location, id)
    else
      :error -> {:error, :not_found}
      error -> error
    end
  end

  defp list_source(project, "sample", _), do: SampleSource.list(project)
  defp list_source(project, provider, location), do: @adapters[provider].list(project, location)

  defp fetch_source(project, "sample", _, id), do: SampleSource.fetch(project, id)

  defp fetch_source(project, provider, location, id),
    do: @adapters[provider].fetch(project, id, location)
end
