defmodule HanchoWeb.ProjectControllerTest do
  use HanchoWeb.ConnCase, async: false

  alias Hancho.Adapters.Sources
  alias Hancho.Execution.Run
  alias Hancho.{Factory, Projects}

  test "creates projects, saves their sources, and scopes each board", %{conn: conn} do
    assert html_response(get(conn, ~p"/projects/new"), 200) =~ "Beadwork checkout path"

    assert redirected_to(create_project("automation", "Automation", %{"sample" => "1"})) ==
             "/projects/automation"

    assert redirected_to(create_project("design", "Design research")) == "/projects/design"

    board = html_response(get(build_conn(), ~p"/projects/automation"), 200)
    assert board =~ "Verify a release checklist"

    empty_board = html_response(get(build_conn(), ~p"/projects/design"), 200)
    assert empty_board =~ "Automation"
    assert empty_board =~ "Design research"
    refute empty_board =~ "Verify a release checklist"

    assert {:ok, %{"sample" => nil}} = Projects.work_sources("automation")
    assert {:ok, sources} = Projects.work_sources("design")
    assert sources == %{}
    assert {:error, :not_found} = Factory.start("design", "software-1")

    assert redirected_to(
             post(build_conn(), ~p"/projects/design/settings", %{
               "settings" => %{"name" => "Product research", "sample" => "1"}
             })
           ) == "/projects/design"

    assert {:ok, %{name: "Product research"}} = Projects.fetch_project("design")

    assert html_response(get(build_conn(), ~p"/projects/design"), 200) =~
             "Verify a release checklist"

    assert html_response(create_project("bad-source", "Invalid", %{"github" => "bad"}), 422) =~
             "Enter a GitHub repository as owner/repository."

    assert {:error, :not_found} = Projects.fetch_project("bad-source")
    assert html_response(create_project("new", "Reserved"), 422) =~ "project key"
    assert html_response(create_project("design", "Duplicate"), 422) =~ "project"
  end

  test "reads only each project's GitHub repository" do
    previous = Application.fetch_env!(:jido_connect_github, :github_req_options)

    on_exit(fn ->
      Application.put_env(:jido_connect_github, :github_req_options, previous)
    end)

    Application.put_env(:jido_connect_github, :github_req_options,
      plug: fn conn ->
        [_, "repos", "test-owner", repo, "issues" | _] = String.split(conn.request_path, "/")

        issue = %{
          number: 7,
          state: "open",
          title: "Issue in " <> repo,
          updated_at: "2026-11-25T18:00:00Z"
        }

        Req.Test.json(
          conn,
          if(String.ends_with?(conn.request_path, "/issues"), do: [issue], else: issue)
        )
      end
    )

    assert redirected_to(
             create_project("source-a", "Source A", %{"github" => "test-owner/first"})
           ) ==
             "/projects/source-a"

    assert redirected_to(
             create_project("source-b", "Source B", %{"github" => "test-owner/second"})
           ) ==
             "/projects/source-b"

    assert {:ok, [%{id: first, project: "source-a"}]} = Sources.list("source-a")
    assert {:ok, [%{id: second, project: "source-b"}]} = Sources.list("source-b")
    assert first == "github:test-owner:first:7"
    assert second == "github:test-owner:second:7"
    assert {:error, :not_found} = Sources.fetch("source-b", first)
    assert {:ok, %{id: ^second, title: "Issue in second"}} = Sources.fetch("source-b", second)
  end

  test "scopes flow defaults, run slots, reviews, and receipts to each project" do
    enabled = Application.fetch_env!(:hancho, :flow_editor)
    Application.put_env(:hancho, :flow_editor, true)
    on_exit(fn -> Application.put_env(:hancho, :flow_editor, enabled) end)

    assert redirected_to(create_project("flow-a", "Project A", %{"sample" => "1"})) ==
             "/projects/flow-a"

    assert redirected_to(create_project("flow-b", "Project B", %{"sample" => "1"})) ==
             "/projects/flow-b"

    first = publish("flow-a", "Project A flow")
    second = publish("flow-b", "Project B flow")

    assert %{"drafts" => [%{"name" => "Project A flow"}], "active_revision_id" => ^first} =
             build_conn() |> get(~p"/projects/flow-a/flow-api") |> json_response(200)

    build_conn()
    |> put(~p"/projects/flow-b/flow-api/active", %{"revision_id" => first})
    |> json_response(404)

    assert %{"active_revision_id" => ^second} =
             build_conn() |> get(~p"/projects/flow-b/flow-api") |> json_response(200)

    assert html_response(get(build_conn(), ~p"/projects/flow-a/settings"), 200) =~
             "Project A flow · Revision 1"

    assert html_response(get(build_conn(), ~p"/projects/flow-b/flows"), 200) =~
             ~s(data-api-base="/projects/flow-b/flow-api")

    Application.put_env(:hancho, :flow_editor, false)

    assert {:ok, %{id: first_run, state: :waiting}} = Factory.start("flow-a", "software-1")
    assert {:ok, %{id: second_run, state: :waiting}} = Factory.start("flow-b", "software-1")
    assert first_run != second_run
    assert Ash.get!(Run, first_run).workflow_revision_id == first
    assert Ash.get!(Run, second_run).workflow_revision_id == second
    assert {:error, :resource_busy} = Factory.start("flow-a", "research-1")

    Application.put_env(:hancho, :flow_editor, true)

    assert %{"state" => "completed"} =
             build_conn()
             |> post(~p"/projects/flow-a/flow-api/runs/software-1/review", %{
               "decision" => "approve"
             })
             |> json_response(200)

    assert %{"order" => %{"project" => "flow-a"}} =
             build_conn()
             |> get(~p"/projects/flow-a/flow-api/runs/software-1/receipt")
             |> json_response(200)

    assert {:ok, %{state: :waiting}} = Factory.status("flow-b", "software-1")

    build_conn()
    |> get(~p"/projects/flow-b/flow-api/runs/software-1/receipt")
    |> json_response(404)
  end

  defp create_project(slug, name, sources \\ %{}) do
    params = Map.merge(sources, %{"slug" => slug, "name" => name})
    post(build_conn(), ~p"/projects", %{"project" => params})
  end

  defp publish(project, name) do
    %{"id" => draft, "lock_version" => version} =
      build_conn()
      |> post(~p"/projects/#{project}/flow-api/drafts", %{name: name})
      |> json_response(200)

    %{"revision" => %{"id" => revision}} =
      build_conn()
      |> post(~p"/projects/#{project}/flow-api/drafts/#{draft}/publish", %{lock_version: version})
      |> json_response(200)

    assert %{"active_revision_id" => ^revision} =
             build_conn()
             |> put(~p"/projects/#{project}/flow-api/active", %{revision_id: revision})
             |> json_response(200)

    revision
  end
end
