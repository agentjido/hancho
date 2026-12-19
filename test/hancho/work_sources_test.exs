defmodule Hancho.WorkSourcesTest do
  use ExUnit.Case, async: false

  alias Hancho.Adapters.Sources

  @team "1cdce96c-c5e3-4b88-b8a8-9bfc942aa5df"
  @issue "5e3f5691-e7de-4fba-8f39-3cd9cfdc4a31"

  test "admits a GitHub issue and keeps its snapshot when the source fails" do
    config(:hancho, :enabled_work_sources, ["github", "sample"])
    config(:hancho, :github_repo, "Example/Repo")

    issue = %{
      "number" => 42,
      "state" => "open",
      "title" => "Imported issue",
      "body" =>
        "Add the check.\n\n## Acceptance Criteria\n- Check runs.\n\n## Notes\nOther text.",
      "updated_at" => "2026-11-25T18:00:00Z"
    }

    pull_request = Map.merge(issue, %{"number" => 43, "pull_request" => %{}})

    config(:jido_connect_github, :github_req_options,
      plug: fn conn ->
        assert conn.method == "GET"

        case conn.request_path do
          "/repos/example/repo/issues" ->
            conn = Plug.Conn.fetch_query_params(conn)
            assert conn.query_params["state"] == "open"
            Req.Test.json(conn, [issue, pull_request])

          "/repos/example/repo/issues/42" ->
            Req.Test.json(conn, issue)
        end
      end
    )

    assert {:ok, orders} = Sources.list("demo")
    assert [order] = Enum.filter(orders, &(&1.source == "github"))
    assert order.id == "github:example:repo:42"
    assert order.acceptance == "- Check runs."
    assert {:error, :not_found} = Sources.fetch("demo", "github:other:repo:42")

    assert {:ok, %{id: run_id, state: :waiting}} = Hancho.Factory.start("demo", order.id)
    assert {:ok, saved} = Hancho.Adapters.AshJournal.snapshot(run_id)
    assert saved.source == "github"
    assert saved.source_revision == issue["updated_at"]
    assert saved.source_url == "https://github.com/example/repo/issues/42"

    Application.put_env(:hancho, :github_repo, nil)

    assert {:partial, orders, [{"github", :missing_repository}]} =
             Hancho.Factory.list_orders("demo")

    assert Enum.find(orders, &(&1.id == order.id)) == order
    assert Enum.any?(orders, &(&1.id == "software-1"))

    assert {:ok, %{state: :completed}} = Hancho.Factory.review("demo", order.id, "reject")
  end

  test "reads open Linear issues for the configured team" do
    config(:hancho, :enabled_work_sources, ["linear"])
    config(:hancho, :linear_team_id, @team)
    key_name = "HANCHO_LINEAR_API_KEY"
    previous = System.get_env(key_name)

    on_exit(fn ->
      if previous, do: System.put_env(key_name, previous), else: System.delete_env(key_name)
    end)

    System.put_env(key_name, "linear-test-key")

    issue = %{
      "id" => @issue,
      "title" => "Linear task",
      "description" => nil,
      "url" => "https://linear.app/example/issue/ENG-42",
      "updatedAt" => "2026-11-25T18:00:00Z",
      "team" => %{"id" => @team},
      "state" => %{"type" => "started"}
    }

    config(:jido_connect_linear, :linear_req_options,
      plug: fn conn ->
        assert conn.method == "POST"
        assert Plug.Conn.get_req_header(conn, "authorization") == ["linear-test-key"]
        {:ok, body, conn} = Plug.Conn.read_body(conn)

        case Jason.decode!(body)["variables"] do
          %{"filter" => %{"team" => %{"id" => %{"eq" => @team}}}} ->
            completed = %{issue | "state" => %{"type" => "completed"}}
            Req.Test.json(conn, %{"data" => %{"issues" => %{"nodes" => [issue, completed]}}})

          %{"id" => @issue} ->
            Req.Test.json(conn, %{"data" => %{"issue" => issue}})
        end
      end
    )

    assert {:ok, [order]} = Sources.list("demo")
    assert order.id == "linear:#{@team}:#{@issue}"
    assert order.requirements == "No description was provided."
    assert order.source_url == issue["url"]
    assert {:ok, ^order} = Sources.fetch("demo", order.id)
    assert {:error, :not_found} = Sources.fetch("demo", "linear:#{@issue}:#{@issue}")
  end

  defp config(app, key, value) do
    previous = Application.fetch_env(app, key)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(app, key, value)
        :error -> Application.delete_env(app, key)
      end
    end)

    Application.put_env(app, key, value)
  end
end
