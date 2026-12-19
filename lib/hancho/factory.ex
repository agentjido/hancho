defmodule Hancho.Factory do
  @moduledoc "Application entry points for factory intake, review, and run inspection."

  alias Hancho.Agents.{Coordinator, Foreman, Project}
  alias Hancho.Factory.{AgentTree, WorkOrder}
  alias Hancho.Flows.Library
  alias Jido.{Durable, Signal}

  @instance Hancho.Jido
  @terminal_states [:completed, :failed]

  def list_orders(project) do
    with :ok <- select_project(project),
         {:ok, saved} <- journal().list_orders(project) do
      source = Application.fetch_env!(:hancho, :work_source)

      case source.list(project) do
        {:ok, orders} -> {:ok, merge_orders(saved, orders)}
        {:partial, orders, failures} -> {:partial, merge_orders(saved, orders), failures}
        {:error, _} = error -> error
      end
    end
  end

  defp merge_orders(saved, incoming), do: Enum.uniq_by(saved ++ incoming, & &1.id)

  def start(project, order_id) do
    with {:ok, ref} <- run_ref(project, order_id) do
      :global.trans(
        {{__MODULE__, ref.id}, self()},
        fn -> start_run(project, order_id, ref) end,
        [node()]
      )
    end
  end

  defp start_run(project, order_id, ref) do
    case Durable.status(@instance, ref) do
      {:ok, status} ->
        finish(project, status)

      {:error, :not_found} ->
        with {:ok, order} <- order_input(ref.id, project, order_id), do: start_order(order, ref)

      error ->
        error
    end
  end

  def status(project, order_id) do
    with {:ok, ref} <- run_ref(project, order_id),
         {:ok, status} <- Durable.status(@instance, ref),
         do: observe(status)
  end

  def resume(project, order_id) do
    with {:ok, ref} <- run_ref(project, order_id),
         {:ok, status} <- Durable.status(@instance, ref) do
      if status.state in @terminal_states do
        finish(project, status)
      else
        with :ok <- admit(project, ref.id),
             {:ok, resumed} <- Durable.resume(@instance, ref),
             do: finish(project, resumed)
      end
    end
  end

  def review(project, order_id, decision) when decision in ["approve", "reject"] do
    with {:ok, ref} <- run_ref(project, order_id),
         {:ok, status} <- Durable.status(@instance, ref),
         do: review_status(project, status, decision)
  end

  def review(_project, _order_id, _decision), do: {:error, :invalid_decision}

  defp review_status(project, %{state: :waiting, ref: ref, waits: [wait]}, decision) do
    option = review_option(wait)

    signal =
      Signal.new!(option.event, Map.put(option.match, :decision, decision),
        id: ref.id <> ":" <> decision,
        source: "/hancho/review"
      )

    with :ok <- admit(project, ref.id),
         {:ok, status} <- Durable.signal(@instance, ref, wait.id, signal),
         do: finish(project, status, %{decision: decision, evidence: option.match.evidence})
  end

  defp review_status(project, %{state: :completed, ref: ref} = status, decision) do
    case Durable.result(@instance, ref) do
      {:ok, %{decision: ^decision}} -> finish(project, status)
      _ -> {:error, :review_closed}
    end
  end

  defp review_status(_project, _status, _decision), do: {:error, :review_closed}

  defp select_project(project) do
    with {:ok, _} <-
           AgentTree.call(Coordinator, Coordinator.select_project_signal!(%{project: project})),
         do: :ok
  end

  defp order_input(id, project, order_id) do
    case journal().snapshot(id) do
      {:ok, nil} ->
        AgentTree.call(
          project,
          Project,
          Project.load_order_signal!(%{project: project, order_id: order_id})
        )

      result ->
        result
    end
  end

  defp start_order(%{project: project} = order, ref) do
    with {:ok, id} <- journal().workflow(ref.id, project),
         {:ok, target} <- target(project, id),
         :ok <- admit(project, ref.id) do
      case capture_order(order, ref, id, target) do
        {:ok, pinned_target, signal} ->
          with {:ok, status} <- Durable.start(@instance, pinned_target, signal, id: ref.id),
               do: finish(project, status)

        {:error, _} = error ->
          with :ok <- release(project, ref.id), do: error
      end
    end
  end

  defp capture_order(order, ref, id, target) do
    with {:ok, %{order: input, revision_id: pinned}} <- journal().admit(ref.id, order, id),
         {:ok, pinned_target} <-
           if(pinned == id, do: {:ok, target}, else: target(order.project, pinned)),
         {:ok, signal} <-
           Signal.new("hancho.order.started", %{order: input, run_id: ref.id},
             id: ref.id,
             source: "/hancho/factory"
           ) do
      {:ok, pinned_target, signal}
    end
  end

  defp target(_, nil), do: Library.target(nil)

  defp target(project, id) do
    with {:ok, revision} <- Library.revision(project, id) do
      Library.target(revision)
    else
      {:error, :not_found} -> {:error, :flow_revision_unavailable}
    end
  end

  defp run_ref(project, order_id) do
    with :ok <- select_project(project),
         do: Durable.ref(@instance, WorkOrder.run_id(project, order_id))
  end

  defp admit(project, id) do
    case reserve(project, id) do
      {:error, {:resource_busy, active_id}} ->
        with {:ok, ref} <- Durable.ref(@instance, active_id),
             {:ok, %{state: state} = status} when state in @terminal_states <-
               Durable.status(@instance, ref),
             {:ok, _} <- finish(project, status) do
          normalize_admission(reserve(project, id))
        else
          {:error, :not_found} -> {:error, :resource_busy}
          {:ok, _in_progress} -> {:error, :resource_busy}
          {:error, _} = error -> error
        end

      result ->
        result
    end
  end

  defp normalize_admission({:error, {:resource_busy, _}}), do: {:error, :resource_busy}
  defp normalize_admission(result), do: result

  defp reserve(project, id),
    do: AgentTree.call(project, Foreman, Foreman.admit_signal!(%{run_id: id}))

  defp release(project, id),
    do: AgentTree.call(project, Foreman, Foreman.release_signal!(%{run_id: id}))

  defp finish(project, status, review \\ %{})

  defp finish(project, %{state: state, ref: ref} = status, review)
       when state in @terminal_states do
    with {:ok, details} <- observe(status, review),
         :ok <- release(project, ref.id) do
      {:ok, details}
    end
  end

  defp finish(_project, status, review), do: observe(status, review)

  defp observe(status, review \\ %{}) do
    with {:ok, details} <- report(status),
         :ok <- journal().observe(Map.merge(review, details)) do
      {:ok, details}
    end
  end

  defp journal, do: Application.fetch_env!(:hancho, :run_journal)

  defp report(%{ref: ref, state: :waiting, waits: [wait]}) do
    {:ok, %{id: ref.id, state: :waiting, evidence: review_option(wait).match.evidence}}
  end

  defp report(%{ref: ref, state: :completed}) do
    with {:ok, outcome} <- Durable.result(@instance, ref),
         do: {:ok, %{id: ref.id, state: :completed, outcome: outcome}}
  end

  defp report(%{ref: ref, state: state}), do: {:ok, %{id: ref.id, state: state}}

  defp review_option(wait), do: Enum.find(wait.options, &(&1.event == "hancho.review.decided"))
end
