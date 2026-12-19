defmodule HanchoWeb.ProjectController do
  use HanchoWeb, :controller

  alias Hancho.{Flows.Library, Projects}
  alias HanchoWeb.{FlowAccess, PageHTML}

  plug :require_local_access

  def allowed?(conn),
    do: Application.get_env(:hancho, :project_management, false) and FlowAccess.loopback?(conn)

  def new(conn, _params), do: form(conn, nil, %{})

  def create(conn, %{"project" => params}) when is_map(params) do
    case Projects.create_project(Map.take(params, ["slug", "name"]), sources(params)) do
      {:ok, project} -> redirect(conn, to: ~p"/projects/#{project.slug}")
      {:error, error} -> conn |> put_status(:unprocessable_entity) |> form(nil, params, error)
    end
  end

  def create(conn, _params), do: new(conn, %{})

  def edit(conn, %{"project" => slug}) do
    with {:ok, project} <- Projects.fetch_project(slug),
         {:ok, sources} <- Projects.work_sources(slug) do
      form(conn, project, Map.put(sources, "name", project.name))
    else
      error -> respond_error(conn, error)
    end
  end

  def update(conn, %{"project" => slug, "settings" => params}) when is_map(params) do
    with {:ok, project} <- Projects.fetch_project(slug) do
      case Projects.configure_project(slug, Map.take(params, ["name"]), sources(params)) do
        {:ok, _} ->
          redirect(conn, to: ~p"/projects/#{slug}")

        {:error, error} ->
          conn |> put_status(:unprocessable_entity) |> form(project, params, error)
      end
    else
      error -> respond_error(conn, error)
    end
  end

  def update(conn, params), do: edit(conn, params)

  defp sources(params) do
    params
    |> Map.take(["sample", "github", "linear", "beadwork"])
    |> Enum.flat_map(fn
      {"sample", value} when value in ["1", nil] ->
        [{"sample", nil}]

      {"sample", _} ->
        []

      {provider, value} when is_binary(value) ->
        case String.trim(value) do
          "" -> []
          location -> [{provider, location}]
        end

      {_provider, _value} ->
        []
    end)
    |> Map.new()
  end

  defp form(conn, project, fields, error \\ nil) do
    with {:ok, projects} <- Projects.list(),
         {:ok, revision} <- current_flow(project) do
      conn
      |> put_view(html: PageHTML)
      |> render(:project_form,
        project: project,
        projects: projects,
        fields: fields,
        error: form_error(error),
        revision: revision,
        flow_editor: FlowAccess.allowed?(conn)
      )
    else
      error -> respond_error(conn, error)
    end
  end

  defp current_flow(nil), do: {:ok, nil}
  defp current_flow(project), do: Library.active_revision(project.slug)

  defp form_error(nil), do: nil

  defp form_error(%Ash.Error.Invalid{errors: [first | _]}) do
    case first do
      %{field: :slug} ->
        "Enter a unique project key with lowercase letters, numbers, and hyphens."

      %{fields: [:slug]} ->
        "A project with this key already exists."

      %{field: :name} ->
        "Enter a project name with 1–80 characters."

      %{field: :location, message: message} ->
        message

      _ ->
        "Check the project and source settings."
    end
  end

  defp form_error(_), do: "Hancho could not save these settings."

  defp respond_error(conn, {:error, :not_found}),
    do: send_resp(conn, :not_found, "Project not found")

  defp respond_error(conn, {:error, _}),
    do: send_resp(conn, :service_unavailable, "The factory is unavailable.")

  defp require_local_access(conn, _opts) do
    if allowed?(conn), do: conn, else: conn |> send_resp(:not_found, "Not found") |> halt()
  end
end
