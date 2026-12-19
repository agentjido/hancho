defmodule Hancho.Projects do
  @moduledoc "Stores projects and their work source settings."

  use Ash.Domain, otp_app: :hancho

  alias Hancho.Projects.{Project, Source}
  alias Hancho.Repo

  resources do
    resource(Project)
    resource(Source)
  end

  def list, do: Project |> Ash.Query.sort([:name, :slug]) |> Ash.read()

  def fetch_project(slug, opts \\ []) do
    case Ash.get(Project, slug, Keyword.put(opts, :not_found_error?, false)) do
      {:ok, nil} -> {:error, :not_found}
      result -> result
    end
  end

  def create_project(attrs, sources \\ %{}) do
    Repo.transact(fn ->
      with {:ok, project} <- Ash.create(Project, attrs, action: :create),
           :ok <- save_sources(project, sources) do
        {:ok, project}
      end
    end)
  end

  def configure_project(slug, attrs, sources) do
    Repo.transact(fn ->
      with {:ok, project} <- fetch_project(slug),
           {:ok, project} <- Ash.update(project, attrs, action: :configure),
           :ok <- save_sources(project, sources) do
        {:ok, project}
      end
    end)
  end

  def work_sources(slug) do
    with {:ok, project} <- fetch_project(slug, load: :sources) do
      {:ok, source_settings(project)}
    end
  end

  defp source_settings(%Project{legacy_sources: true}) do
    settings = %{
      "sample" => nil,
      "github" => Application.get_env(:hancho, :github_repo),
      "linear" => Application.get_env(:hancho, :linear_team_id),
      "beadwork" => legacy_beadwork_directory()
    }

    Map.take(settings, Application.fetch_env!(:hancho, :enabled_work_sources))
  end

  defp source_settings(project), do: Map.new(project.sources, &{&1.provider, &1.location})

  defp legacy_beadwork_directory do
    with path when is_binary(path) <- Application.get_env(:hancho, :beadwork_directory),
         do: Path.expand(path)
  end

  defp save_sources(project, sources) do
    with {:ok, project} <- Ash.load(project, :sources),
         :ok <-
           each(project.sources, fn source ->
             if Map.get(sources, source.provider, :disabled) == source.location,
               do: :ok,
               else: Ash.destroy(source)
           end) do
      previous = Map.new(project.sources, &{&1.provider, &1.location})

      each(sources, fn {provider, location} ->
        if Map.get(previous, provider, :disabled) == location do
          :ok
        else
          Ash.create(
            Source,
            %{project_slug: project.slug, provider: provider, location: location},
            action: :create
          )
        end
      end)
    end
  end

  defp each(entries, fun) do
    Enum.reduce_while(entries, :ok, fn entry, :ok ->
      case fun.(entry) do
        {:error, _} = error -> {:halt, error}
        _ -> {:cont, :ok}
      end
    end)
  end
end
