defmodule Hancho.Adapters.AshJournal do
  @moduledoc "SQLite-backed records of work admission and Jido run milestones."

  @behaviour Hancho.Ports.RunJournal

  require Ash.Query

  alias Hancho.Execution.{Outcome, Review, Run}
  alias Hancho.Flows.Library
  alias Hancho.Repo
  alias Hancho.Work.WorkOrder

  @milestones [:waiting, :completed, :failed]
  @terminal [:completed, :failed]

  @impl true
  def list_orders(project) do
    with {:ok, orders} <- WorkOrder |> Ash.Query.filter(project == ^project) |> Ash.read() do
      {:ok, Enum.map(orders, &struct!(Hancho.Factory.WorkOrder, order_input(&1)))}
    end
  end

  @impl true
  def snapshot(id) do
    with {:ok, order} <- get(WorkOrder, id) do
      {:ok, if(order, do: order_input(order))}
    end
  end

  @impl true
  def workflow(id, project) do
    with {:ok, run} <- get(Run, id) do
      case run do
        nil ->
          with {:ok, revision} <- Library.active_revision(project),
               do: {:ok, revision && revision.id}

        %Run{workflow_revision_id: nil} ->
          {:ok, nil}

        %Run{workflow_revision_id: revision, execution_profile: "sample-v1"} ->
          {:ok, revision}

        %Run{} ->
          {:error, :flow_revision_unavailable}
      end
    end
  end

  @impl true
  def admit(id, order, revision_id) do
    Repo.transact(fn ->
      with {:ok, existing} <- snapshot(id),
           {:ok, input} <- capture(existing, id, order),
           {:ok, run} <- get(Run, id),
           {:ok, stored} <- open_run(run, id, revision_id) do
        {:ok, %{order: input, revision_id: stored.workflow_revision_id}}
      end
    end)
  end

  @impl true
  def observe(%{id: id, state: state} = report) when state in @milestones do
    case Repo.transact(fn ->
           # Runs started before Ash have no captured order in this store.
           case get(Run, id) do
             {:ok, nil} -> {:ok, nil}
             {:ok, run} -> record(run, report)
             error -> error
           end
         end) do
      {:ok, _} -> :ok
      {:error, _} = error -> error
    end
  end

  def observe(_report), do: :ok

  defp capture(nil, id, order) do
    attrs = order |> Map.put(:external_id, order.id) |> Map.put(:id, id)

    with {:ok, stored} <- Ash.create(WorkOrder, attrs, action: :capture),
         do: {:ok, order_input(stored)}
  end

  defp capture(existing, _id, _order), do: {:ok, existing}

  defp order_input(stored) do
    stored
    |> Map.take([
      :project,
      :kind,
      :title,
      :requirements,
      :acceptance,
      :source_revision,
      :source,
      :source_url
    ])
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.put(:id, stored.external_id)
  end

  defp open_run(nil, id, revision_id) do
    Ash.create(
      Run,
      %{
        id: id,
        work_order_id: id,
        workflow_revision_id: revision_id,
        execution_profile: revision_id && "sample-v1"
      },
      action: :admit
    )
  end

  defp open_run(run, _id, _revision_id), do: {:ok, run}

  defp record(run, report) do
    outcome = Map.get(report, :outcome, report)

    with :ok <- record_review(run.id, outcome),
         :ok <- record_delivery(run.id, outcome) do
      advance(run, report.state)
    end
  end

  defp record_review(id, %{evidence: %{summary: summary, artifact: artifact}} = report) do
    with {:ok, review} <- get(Review, id),
         {:ok, review} <- request_review(review, id, summary, artifact) do
      decide(review, Map.get(report, :decision))
    end
  end

  defp record_review(_id, _report), do: :ok

  defp request_review(nil, id, summary, artifact) do
    Ash.create(
      Review,
      %{run_id: id, evidence_summary: summary, evidence_artifact: artifact},
      action: :request
    )
  end

  defp request_review(review, _id, _summary, _artifact), do: {:ok, review}

  defp decide(_review, nil), do: :ok
  defp decide(%{decision: decision}, decision), do: :ok

  defp decide(%{decision: nil} = review, decision) do
    with {:ok, _} <- Ash.update(review, %{decision: decision}, action: :decide), do: :ok
  end

  defp decide(_review, _decision), do: {:error, :review_decision_conflict}

  defp record_delivery(id, %{decision: "approve", receipt: receipt}) do
    case get(Outcome, id) do
      {:ok, nil} ->
        with {:ok, _} <-
               Ash.create(Outcome, %{run_id: id, receipt: receipt}, action: :record_delivery),
             do: :ok

      {:ok, %{receipt: ^receipt}} ->
        :ok

      {:ok, _outcome} ->
        {:error, :delivery_receipt_conflict}

      error ->
        error
    end
  end

  defp record_delivery(_id, _outcome), do: :ok

  defp advance(%{state: state} = run, state), do: {:ok, run}
  defp advance(%{state: state} = run, _next) when state in @terminal, do: {:ok, run}
  defp advance(run, state), do: Ash.update(run, %{state: state}, action: :record_milestone)

  defp get(resource, id), do: Ash.get(resource, id, not_found_error?: false)
end
