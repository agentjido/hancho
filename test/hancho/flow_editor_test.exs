defmodule Hancho.FlowEditorTest do
  use HanchoWeb.ConnCase, async: false

  alias Hancho.Adapters.{AshJournal, SampleSource}
  alias Hancho.Agents.Foreman
  alias Hancho.Execution.Run
  alias Hancho.Factory
  alias Hancho.Factory.{AgentTree, WorkOrder}
  alias Hancho.Flows.{EditorGraph, Library}

  @project "demo"

  defmodule Orders do
    @behaviour Hancho.Ports.WorkSource

    def list(_project), do: {:ok, []}

    def fetch(project, id) do
      with {:ok, order} <- SampleSource.fetch(project, "software-1"), do: {:ok, %{order | id: id}}
    end
  end

  setup do
    original = Application.fetch_env!(:hancho, :work_source)
    enabled = Library.enabled?()
    Application.put_env(:hancho, :flow_editor, true)
    Application.put_env(:hancho, :work_source, Orders)

    on_exit(fn ->
      Library.select(@project, nil)
      Application.put_env(:hancho, :flow_editor, enabled)
      Application.put_env(:hancho, :work_source, original)
    end)
  end

  test "invalid graphs fail publication before an action can run" do
    template = EditorGraph.template()
    invalid_action = put_in(template, ["nodes", Access.at(1), "version"], 2)
    assert {:error, [%{field: "graph"}]} = EditorGraph.publish("Invalid", invalid_action)

    unbound =
      update_in(template["edges"], &Enum.reject(&1, fn edge -> edge["kind"] == "evidence" end))

    assert {:error, [%{node: "review", field: "evidence"}]} =
             EditorGraph.publish("Unbound", unbound)

    bypass =
      update_in(template["edges"], &Enum.reject(&1, fn edge -> edge["kind"] == "decision" end))

    assert {:error, [%{field: "graph"}]} = EditorGraph.publish("Bypass", bypass)

    loop = graph_with_note("Cycle")

    loop =
      update_in(
        loop["edges"],
        &[
          %{"id" => "back", "source" => "review", "target" => "note-test", "kind" => "after"} | &1
        ]
      )

    assert {:error, [%{field: "graph"}]} = EditorGraph.publish("Cycle", loop)

    assert {:error, [%{field: "graph"}]} =
             EditorGraph.publish("Cycle", evidence_cycle(graph_with_note("Cycle")))
  end

  test "draft layout persists and published graphs are immutable" do
    {:ok, draft} = Library.create(@project, "Release evidence", nil)
    graph = graph_with_note("First note")

    layout = %{
      "positions" => %{"note-test" => %{"x" => 50, "y" => 60}},
      "viewport" => %{"x" => 10, "y" => 12, "zoom" => 0.75}
    }

    {:ok, saved} = Library.save(@project, draft.id, draft.lock_version, graph, layout)
    assert {:ok, %{graph: ^graph, layout: ^layout}} = Library.open(@project, draft.id)

    assert {:error, :conflict} =
             Library.save(@project, draft.id, draft.lock_version, graph, layout)

    assert {:error, :conflict} = Library.publish(@project, draft.id, draft.lock_version)
    assert {:error, :not_found} = Library.select(@project, draft.id)
    assert {:error, :not_found} = Library.open("other", draft.id)

    assert {:ok, %{graph: ^graph, layout: ^layout}} =
             Library.create(@project, "Duplicate", draft.id)

    {:ok, %{revision: first, lock_version: version}} =
      Library.publish(@project, draft.id, saved.lock_version)

    new_graph = graph_with_note("Second note")
    {:ok, saved} = Library.save(@project, draft.id, version, new_graph, layout)
    {:ok, %{revision: second}} = Library.publish(@project, draft.id, saved.lock_version)
    assert first.number == 1
    assert second.number == 2
    refute first.digest == second.digest
    assert {:ok, %{graph: ^graph}} = Library.revision(@project, first.id)
    assert {:ok, %{graph: ^new_graph}} = Library.revision(@project, second.id)
    assert {:ok, %{active_revision_id: id}} = Library.select(@project, first.id)
    assert id == first.id
  end

  test "a restarted Flow retains its revision and repeated review keeps one receipt" do
    first = publish("Waiting revision", "Original evidence")
    second = publish("Next revision", "New evidence")
    assert {:ok, _} = Library.select(@project, first.id)
    order = "restart-approval"

    results =
      1..2
      |> Enum.map(fn _ -> Task.async(fn -> Factory.start(@project, order) end) end)
      |> Task.await_many(15_000)

    assert [{:ok, %{id: id, state: :waiting}}, {:ok, %{id: id, state: :waiting}}] = results
    assert Ash.get!(Run, id).workflow_revision_id == first.id
    assert {:ok, _} = Library.select(@project, second.id)

    assert :ok = Supervisor.terminate_child(Hancho.Supervisor, Hancho.Jido)
    assert {:ok, _pid} = Supervisor.restart_child(Hancho.Supervisor, Hancho.Jido)

    assert {:ok, %{state: :waiting, evidence: %{artifact: artifact}}} =
             Factory.status(@project, order)

    assert String.ends_with?(artifact, "Original evidence")

    assert {:ok, %{state: :completed, outcome: %{receipt: receipt} = outcome}} =
             Factory.review(@project, order, "approve")

    path = Path.join(Application.fetch_env!(:hancho, :state_dir), receipt)
    contents = File.read!(path)
    assert %{"evidence" => %{"artifact" => ^artifact}} = Jason.decode!(contents)
    assert {:ok, %{outcome: ^outcome}} = Factory.review(@project, order, "approve")
    assert {:error, :review_closed} = Factory.review(@project, order, "reject")
    assert contents == File.read!(path)

    assert %{
             workflow_revision_id: revision,
             review: %{decision: "approve"},
             outcome: %{receipt: ^receipt}
           } =
             Ash.get!(Run, id, load: [:review, :outcome])

    assert revision == first.id
    next = "restart-rejection"
    assert {:ok, %{id: next_id, evidence: %{artifact: artifact}}} = Factory.start(@project, next)
    assert String.ends_with?(artifact, "New evidence")
    assert {:ok, %{outcome: rejected}} = Factory.review(@project, next, "reject")
    refute Map.has_key?(rejected, :receipt)

    assert %{workflow_revision_id: revision, review: %{decision: "reject"}, outcome: nil} =
             Ash.get!(Run, next_id, load: [:review, :outcome])

    assert revision == second.id
    refute File.exists?(Path.join(Path.dirname(path), next_id <> ".json"))
  end

  test "start retries use the admission record when the first checkpoint was never written" do
    first = publish("Admitted revision", "Admitted evidence")
    second = publish("Later default", "Later evidence")
    id = "admitted-before-checkpoint"
    run_id = WorkOrder.run_id(@project, id)
    {:ok, order} = Orders.fetch(@project, id)
    assert :ok = AgentTree.call("demo", Foreman, Foreman.admit_signal!(%{run_id: run_id}))

    assert {:ok, %{revision_id: revision}} =
             AshJournal.admit(run_id, Map.from_struct(order), first.id)

    assert revision == first.id
    assert {:error, :not_found} = Factory.status(@project, id)
    assert {:ok, _} = Library.select(@project, second.id)

    assert {:ok, %{state: :waiting, evidence: %{artifact: artifact}}} =
             Factory.start(@project, id)

    assert String.ends_with?(artifact, "Admitted evidence")
    assert {:ok, %{state: :completed}} = Factory.review(@project, id, "reject")
  end

  test "the editor and API require the local flag and a loopback connection" do
    assert html_response(get(build_conn(), ~p"/flows"), 200) =~ "flow-editor"
    remote = %{build_conn() | remote_ip: {192, 0, 2, 1}}
    assert response(get(remote, ~p"/flows"), 404) == "Not found"
    assert response(get(remote, ~p"/flow-api"), 404) == "Not found"
    Application.put_env(:hancho, :flow_editor, false)
    assert response(get(build_conn(), ~p"/flows"), 404) == "Not found"
    assert response(get(build_conn(), ~p"/flow-api"), 404) == "Not found"
  end

  test "a damaged published definition leaves the Foreman slot available" do
    broken = publish("Damaged revision", "Original evidence")
    assert {:ok, _} = Library.select(@project, broken.id)
    Hancho.Repo.query!("UPDATE flow_revisions SET digest = 'invalid' WHERE id = ?", [broken.id])

    assert {:error, :flow_revision_unavailable} = Factory.start(@project, "damaged-flow")
    id = WorkOrder.run_id(@project, "damaged-flow")
    assert Ash.get!(Run, id, not_found_error?: false) == nil

    assert {:ok, _} = Library.select(@project, nil)
    assert {:ok, %{state: :waiting, id: next_id}} = Factory.start(@project, "after-damaged-flow")
    assert Ash.get!(Run, next_id).workflow_revision_id == nil
    assert {:ok, %{state: :completed}} = Factory.review(@project, "after-damaged-flow", "reject")
  end

  defp publish(name, note) do
    {:ok, draft} = Library.create(@project, name, nil)

    {:ok, saved} =
      Library.save(@project, draft.id, draft.lock_version, graph_with_note(note), draft.layout)

    {:ok, %{revision: revision}} = Library.publish(@project, draft.id, saved.lock_version)
    revision
  end

  defp graph_with_note(note) do
    graph = EditorGraph.template()
    fixed = Enum.reject(graph["edges"], &(&1["kind"] == "evidence"))

    %{
      graph
      | "nodes" => graph["nodes"] ++ [note_node("note-test", note)],
        "edges" => fixed ++ [evidence("prepare", "note-test"), evidence("note-test", "review")]
    }
  end

  defp evidence_cycle(graph) do
    %{
      graph
      | "nodes" => graph["nodes"] ++ [note_node("note-other", "Second note")],
        "edges" =>
          Enum.filter(graph["edges"], &(&1["source"] != "prepare")) ++
            [evidence("note-other", "note-test"), evidence("note-test", "note-other")]
    }
  end

  defp note_node(id, note), do: %{"id" => id, "kind" => "note", "version" => 1, "note" => note}

  defp evidence(source, target) do
    %{
      "id" => "evidence-#{source}-#{target}",
      "source" => source,
      "target" => target,
      "kind" => "evidence"
    }
  end
end
