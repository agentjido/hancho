defmodule HanchoWeb.PageController do
  use HanchoWeb, :controller

  alias Hancho.{Factory, Projects}
  alias HanchoWeb.ProjectController

  @project "demo"

  def home(conn, _params), do: board(conn, @project)
  def project(conn, %{"project" => project}), do: board(conn, project)

  def start(conn, %{"id" => id}), do: respond(conn, Factory.start(project_id(conn), id))
  def resume(conn, %{"id" => id}), do: respond(conn, Factory.resume(project_id(conn), id))

  def review(conn, %{"id" => id} = params) do
    respond(conn, Factory.review(project_id(conn), id, params["decision"]))
  end

  defp board(conn, slug) do
    with {:ok, project} <- Projects.fetch_project(slug),
         {:ok, projects} <- Projects.list() do
      load_orders(conn, project, projects)
    else
      {:error, :not_found} -> send_resp(conn, :not_found, "Project not found")
      {:error, _} -> send_resp(conn, :service_unavailable, "The factory is unavailable.")
    end
  end

  defp load_orders(conn, project, projects) do
    case Factory.list_orders(project.slug) do
      {:ok, orders} ->
        render_orders(conn, project, projects, orders, [])

      {:partial, orders, failures} ->
        render_orders(conn, project, projects, orders, Enum.map(failures, &elem(&1, 0)))

      {:error, :not_found} ->
        send_resp(conn, :not_found, "Project not found")

      {:error, _error} ->
        conn |> put_status(:service_unavailable) |> render_orders(project, projects, [], [])
    end
  end

  defp render_orders(conn, project, projects, orders, failures) do
    kind = filter_kind(conn.query_params["kind"])
    query = filter_query(conn.query_params["q"])
    search = String.downcase(query)

    items =
      orders
      |> Enum.filter(&matches?(&1, kind, search))
      |> Enum.map(&work_item/1)

    render(conn, :home,
      project: project,
      projects: projects,
      manage_projects: ProjectController.allowed?(conn),
      items: items,
      total: length(orders),
      kind: kind,
      query: query,
      available: conn.status != 503,
      source_failures: failures,
      flow_editor: HanchoWeb.FlowAccess.allowed?(conn)
    )
  end

  defp filter_kind(kind) when kind in ["software", "research"], do: kind
  defp filter_kind(_), do: ""

  defp filter_query(query) when is_binary(query),
    do: query |> String.trim() |> String.slice(0, 120)

  defp filter_query(_), do: ""

  defp matches?(order, kind, query) do
    (kind == "" or order.kind == kind) and
      (query == "" or
         Enum.any?([order.id, order.title, order.requirements], fn text ->
           String.contains?(String.downcase(text), query)
         end))
  end

  defp work_item(order) do
    case Factory.status(order.project, order.id) do
      {:ok, run} -> {order, run}
      {:error, :not_found} -> {order, %{state: :new}}
      {:error, _} -> {order, %{state: :unavailable}}
    end
  end

  defp project_id(conn), do: Map.get(conn.path_params, "project", @project)
  defp board_path(%{path_params: %{"project" => project}}), do: ~p"/projects/#{project}"
  defp board_path(_conn), do: ~p"/"

  defp respond(conn, {:ok, _}), do: redirect(conn, to: board_path(conn))

  defp respond(conn, {:error, reason}) do
    message =
      case reason do
        :resource_busy -> "Finish the active work order before you start another."
        :execution_busy -> "The active run is already in progress."
        :flow_revision_unavailable -> "The published flow definition is unavailable."
        :review_closed -> "This run no longer accepts that decision."
        :invalid_decision -> "Select Approve or Reject."
        :not_found -> "The work order or run is unavailable."
        _ -> "The factory could not complete this request."
      end

    conn |> put_flash(:error, message) |> redirect(to: board_path(conn))
  end
end
