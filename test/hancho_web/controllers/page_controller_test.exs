defmodule HanchoWeb.PageControllerTest do
  use HanchoWeb.ConnCase

  alias Hancho.Execution.Run

  test "lists work on a project board and filters orders by type and text", %{conn: conn} do
    assert build_conn() |> get(~p"/projects/missing") |> response(404) == "Project not found"

    page =
      conn
      |> get(~p"/projects/demo?#{%{kind: "software", q: "SOFTWARE-1"}}")
      |> html_response(200)

    assert page =~ "data-jidoka-theme=\"system\""
    assert page =~ ~r/Showing 1 of \d+ work orders/
    assert page =~ "Verify a release checklist"
    refute page =~ "Prepare a research brief outline"
  end

  test "admits one order, records approval, and accepts the next order", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200)
    assert page =~ "Verify a release checklist"
    assert page =~ "Prepare a research brief outline"

    assert redirected_to(post(build_conn(), ~p"/projects/demo/orders/software-1/start")) ==
             "/projects/demo"

    assert {:ok, %{state: :waiting, id: id, evidence: %{summary: "Sample release checklist"}}} =
             Hancho.Factory.status("demo", "software-1")

    assert %{state: :waiting, work_order: order, review: review, outcome: nil} =
             Ash.get!(Run, id, load: [:work_order, :review, :outcome])

    assert order.external_id == "software-1"
    assert order.source_revision == "fixture-1"
    assert review.evidence_summary == "Sample release checklist"
    assert is_nil(review.decision)

    assert {:error, :resource_busy} = Hancho.Factory.start("demo", "research-1")
    research_run_id = Hancho.Factory.WorkOrder.run_id("demo", "research-1")
    assert is_nil(Ash.get!(Run, research_run_id, not_found_error?: false))

    page = build_conn() |> get(~p"/projects/demo") |> html_response(200)
    assert page =~ ~r/data-stage="review".*Sample release checklist/s
    assert page =~ "Sample release checklist"

    assert redirected_to(
             post(build_conn(), ~p"/projects/demo/orders/software-1/review", %{
               "decision" => "approve"
             })
           ) == "/projects/demo"

    page = build_conn() |> get(~p"/projects/demo") |> html_response(200)
    assert page =~ ~r/data-stage="done".*Verify a release checklist.*Approved/s

    assert {:ok, %{state: :completed, outcome: %{receipt: receipt}}} =
             Hancho.Factory.status("demo", "software-1")

    state_dir = Application.fetch_env!(:hancho, :state_dir)
    assert receipt == "outcomes/#{id}.json"

    assert %{"order" => %{"source_revision" => "fixture-1"}} =
             state_dir |> Path.join(receipt) |> File.read!() |> Jason.decode!()

    assert %{state: :completed, review: %{decision: "approve"}, outcome: %{receipt: ^receipt}} =
             Ash.get!(Run, id, load: [:review, :outcome])

    assert {:ok, %{state: :completed, id: ^id}} = Hancho.Factory.start("demo", "software-1")
    assert {:error, :review_closed} = Hancho.Factory.review("demo", "software-1", "reject")

    assert {:ok, %{state: :waiting, id: research_id}} = Hancho.Factory.start("demo", "research-1")

    assert {:ok, %{state: :completed, outcome: %{decision: "reject"} = outcome}} =
             Hancho.Factory.review("demo", "research-1", "reject")

    assert %{state: :completed, review: %{decision: "reject"}, outcome: nil} =
             Ash.get!(Run, research_id, load: [:review, :outcome])

    refute Map.has_key?(outcome, :receipt)
    refute File.exists?(Path.join(state_dir, "outcomes/#{research_id}.json"))
  end
end
