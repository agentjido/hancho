defmodule Hancho.Flows.Library do
  @moduledoc "Saves drafts and manages the published flow selected for a project."

  require Ash.Query
  alias Hancho.Flows.{Draft, EditorGraph, ProjectBinding, Revision}
  alias Hancho.{Projects, Repo}

  def enabled?, do: Application.get_env(:hancho, :flow_editor, false)

  def list(project) do
    with {:ok, drafts} <-
           Draft |> Ash.Query.filter(project == ^project) |> Ash.Query.sort(:name) |> Ash.read(),
         {:ok, active} <- active_revision(project) do
      {:ok,
       %{
         drafts: Enum.map(drafts, &Map.take(&1, [:id, :name])),
         active_revision_id: active && active.id
       }}
    end
  end

  def open(project, id) do
    with {:ok, draft} <- scoped_draft(project, id),
         {:ok, revisions} <-
           Revision
           |> Ash.Query.filter(draft_id == ^id)
           |> Ash.Query.sort(number: :desc)
           |> Ash.read() do
      {:ok, Map.put(view(draft), :revisions, Enum.map(revisions, &revision_summary/1))}
    end
  end

  def create(project, name, source_id) when is_binary(name) and byte_size(name) <= 160 do
    graph = EditorGraph.template()

    with {:ok, _} <- Projects.fetch_project(project),
         {:ok, source} <- source(project, source_id, graph),
         {:ok, draft} <-
           Ash.create(Draft, Map.merge(source, %{project: project, name: name}), action: :create) do
      {:ok, view(draft)}
    end
  end

  def create(_, _, _), do: {:error, :invalid_name}

  def save(project, id, version, graph, layout) do
    Repo.transact(fn ->
      with {:ok, draft} <- scoped_draft(project, id),
           :ok <- current_version(draft, version),
           {:ok, graph} <- EditorGraph.draft(graph, layout),
           {:ok, updated} <- Ash.update(draft, %{graph: graph, layout: layout}, action: :save) do
        {:ok, view(updated)}
      end
    end)
  end

  def validate(project, id, graph) do
    with {:ok, draft} <- scoped_draft(project, id),
         {:ok, _} <- EditorGraph.publish(draft.name, graph) do
      {:ok, %{valid: true}}
    end
  end

  def publish(project, id, version) do
    Repo.transact(fn ->
      with {:ok, draft} <- scoped_draft(project, id),
           :ok <- current_version(draft, version),
           {:ok, compiled} <- EditorGraph.publish(draft.name, draft.graph),
           number = draft.revision_count + 1,
           {:ok, updated} <- Ash.update(draft, %{revision_count: number}, action: :publish),
           {:ok, revision} <-
             Ash.create(
               Revision,
               Map.merge(compiled, %{
                 draft_id: draft.id,
                 number: number,
                 graph: draft.graph,
                 layout: draft.layout
               }),
               action: :publish
             ) do
        {:ok, %{revision: revision_summary(revision), lock_version: updated.lock_version}}
      end
    end)
  end

  def select(project, nil), do: bind(project, nil)

  def select(project, revision_id) do
    with {:ok, revision} <- revision(project, revision_id),
         {:ok, _target} <- target(revision) do
      bind(project, revision.id)
    end
  end

  def active_revision(project) do
    with {:ok, binding} <- Ash.get(ProjectBinding, project, not_found_error?: false) do
      case binding do
        %{revision_id: id} when is_binary(id) -> revision(project, id)
        _ -> {:ok, nil}
      end
    end
  end

  def revision(project, id) do
    with {:ok, %Revision{} = revision} <-
           Ash.get(Revision, id, not_found_error?: false, load: :draft),
         true <- revision.draft.project == project do
      {:ok, revision}
    else
      _ -> {:error, :not_found}
    end
  end

  def target(nil), do: {:ok, Hancho.Flows.WorkOrder}
  def target(%Revision{payload: payload, digest: digest}), do: EditorGraph.load(payload, digest)

  def revision_view(%Revision{} = revision) do
    revision
    |> revision_summary()
    |> Map.merge(%{
      name: revision.draft.name,
      graph: revision.graph,
      layout: revision.layout
    })
  end

  defp bind(project, revision_id) do
    with {:ok, _} <- Projects.fetch_project(project),
         {:ok, _} <-
           Ash.create(ProjectBinding, %{project: project, revision_id: revision_id},
             action: :select
           ) do
      {:ok, %{active_revision_id: revision_id}}
    end
  end

  defp scoped_draft(project, id) do
    case Ash.get(Draft, id, not_found_error?: false) do
      {:ok, %Draft{project: ^project} = draft} -> {:ok, draft}
      _ -> {:error, :not_found}
    end
  end

  defp source(_project, nil, template),
    do: {:ok, %{graph: template, layout: EditorGraph.layout(template)}}

  defp source(project, id, _template) do
    with {:ok, draft} <- scoped_draft(project, id), do: {:ok, Map.take(draft, [:graph, :layout])}
  end

  defp current_version(%Draft{lock_version: version}, version), do: :ok
  defp current_version(_, _), do: {:error, :conflict}

  defp view(draft), do: Map.take(draft, [:id, :name, :graph, :layout, :lock_version])
  defp revision_summary(revision), do: Map.take(revision, [:id, :number, :digest])
end
