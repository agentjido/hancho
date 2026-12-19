defmodule Hancho.Flows.WorkOrder do
  @moduledoc "Prepare evidence, obtain a decision, and deliver the outcome."

  use Jido.Flow, name: "hancho_work_order_v1"

  flow do
    step "prepare", [order <- input(:order), run_id <- input(:run_id)] do
      adapter = Application.fetch_env!(:hancho, :work_executor)
      adapter.prepare(order, run_id)
    end

    await("review",
      event: "hancho.review.decided",
      match: %{run_id: input(:run_id), evidence: result("prepare")}
    )

    step "deliver",
         [
           decision <- result("review", :decision),
           evidence <- result("prepare"),
           order <- input(:order),
           run_id <- input(:run_id)
         ] do
      if decision == "approve" do
        adapter = Application.fetch_env!(:hancho, :outcome_sink)

        with {:ok, receipt} <- adapter.record(run_id, %{order: order, evidence: evidence}) do
          {:ok, %{decision: decision, receipt: receipt, evidence: evidence}}
        end
      else
        {:ok, %{decision: decision, evidence: evidence}}
      end
    end

    output(result("deliver"))
  end
end
