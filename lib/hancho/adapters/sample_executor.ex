defmodule Hancho.Adapters.SampleExecutor do
  @behaviour Hancho.Ports.WorkExecutor

  @impl true
  def prepare(%{kind: "software"}, _run_id) do
    {:ok,
     %{
       summary: "Sample release checklist",
       artifact:
         "Scope: list included changes. Verification: run tests. Rollback: restore the prior release."
     }}
  end

  def prepare(%{kind: "research"}, _run_id) do
    {:ok,
     %{
       summary: "Sample brief outline",
       artifact:
         "Sources: product documentation. Criteria: isolation and cost. Open question: maintenance effort."
     }}
  end
end
