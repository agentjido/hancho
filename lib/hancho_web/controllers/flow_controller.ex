defmodule HanchoWeb.FlowController do
  use HanchoWeb, :controller

  alias Hancho.{Factory, Projects}
  alias Hancho.Factory.WorkOrder
  alias Hancho.Flows.{EditorGraph, Library}
  alias Hancho.Execution.Run

  plug :load_project

  defp load_project(conn, _opts) do
    case Projects.fetch_project(Map.get(conn.path_params, "project", "demo")) do
      {:ok, project} ->
        assign(conn, :project, project)

      {:error, :not_found} ->
        conn |> send_resp(:not_found, "Project not found") |> halt()

      {:error, _} ->
        conn |> send_resp(:service_unavailable, "The factory is unavailable.") |> halt()
    end
  end

  def editor(conn, _params), do: render(conn, :editor, order_id: nil)
  def run_page(conn, %{"order_id" => id}), do: render(conn, :editor, order_id: id)

  def index(conn, _params), do: respond(conn, Library.list(conn.assigns.project.slug))

  def built_in(conn, _params) do
    graph = EditorGraph.built_in()
    json(conn, %{name: "Built-in work order", graph: graph, layout: %{"positions" => %{}}})
  end

  def show(conn, %{"id" => id}), do: respond(conn, Library.open(conn.assigns.project.slug, id))

  def revision(conn, %{"id" => id}) do
    with {:ok, revision} <- Library.revision(conn.assigns.project.slug, id) do
      json(conn, Library.revision_view(revision))
    else
      error -> respond(conn, error)
    end
  end

  def create(conn, params),
    do:
      respond(
        conn,
        Library.create(conn.assigns.project.slug, params["name"], params["source_id"])
      )

  def save(conn, %{"id" => id} = params) do
    respond(
      conn,
      Library.save(
        conn.assigns.project.slug,
        id,
        params["lock_version"],
        params["graph"],
        params["layout"]
      )
    )
  end

  def validate(conn, %{"id" => id} = params),
    do: respond(conn, Library.validate(conn.assigns.project.slug, id, params["graph"]))

  def publish(conn, %{"id" => id} = params),
    do: respond(conn, Library.publish(conn.assigns.project.slug, id, params["lock_version"]))

  def select(conn, %{"revision_id" => id}),
    do: respond(conn, Library.select(conn.assigns.project.slug, id))

  def select(conn, _params), do: respond(conn, {:error, :invalid_selection})

  def run(conn, %{"order_id" => order_id}) do
    id = WorkOrder.run_id(conn.assigns.project.slug, order_id)

    with {:ok, status} <- Factory.status(conn.assigns.project.slug, order_id),
         {:ok, row} <- Ash.get(Run, id, not_found_error?: false),
         {:ok, revision} <- run_revision(conn.assigns.project.slug, row) do
      json(conn, %{run: status, revision: revision})
    else
      error -> respond(conn, error)
    end
  end

  def review(conn, %{"order_id" => id, "decision" => decision}) do
    respond(conn, Factory.review(conn.assigns.project.slug, id, decision))
  end

  def review(conn, _params), do: respond(conn, {:error, :invalid_decision})

  def receipt(conn, %{"order_id" => order_id}) do
    id = WorkOrder.run_id(conn.assigns.project.slug, order_id)
    receipt = "outcomes/#{id}.json"

    with {:ok, %Run{outcome: %{receipt: ^receipt}}} <-
           Ash.get(Run, id, not_found_error?: false, load: :outcome),
         {:ok, contents} <-
           File.read(Path.join(Application.fetch_env!(:hancho, :state_dir), receipt)) do
      conn |> put_resp_content_type("application/json") |> send_resp(200, contents)
    else
      _ -> respond(conn, {:error, :not_found})
    end
  end

  defp run_revision(project, %Run{workflow_revision_id: id}) when is_binary(id) do
    with {:ok, revision} <- Library.revision(project, id),
         do: {:ok, Library.revision_view(revision)}
  end

  defp run_revision(_project, _run), do: {:ok, nil}

  defp respond(conn, {:ok, data}), do: json(conn, data)

  defp respond(conn, {:error, [%{message: _} | _] = issues}),
    do: conn |> put_status(422) |> json(%{issues: issues})

  defp respond(conn, {:error, :not_found}), do: error(conn, 404, "The flow or run was not found.")

  defp respond(conn, {:error, :conflict}),
    do: error(conn, 409, "This draft changed. Reopen it before saving.")

  defp respond(conn, {:error, :flow_revision_unavailable}),
    do: error(conn, 409, "The published definition is unavailable.")

  defp respond(conn, {:error, :review_closed}),
    do: error(conn, 409, "This run no longer accepts that decision.")

  defp respond(conn, {:error, _}), do: error(conn, 422, "Hancho could not complete this request.")

  defp error(conn, status, message),
    do: conn |> put_status(status) |> json(%{issues: [%{message: message}]})
end
