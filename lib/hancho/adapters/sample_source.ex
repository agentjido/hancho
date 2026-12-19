defmodule Hancho.Adapters.SampleSource do
  @behaviour Hancho.Ports.WorkSource

  alias Hancho.Factory.WorkOrder

  @orders [
    %WorkOrder{
      id: "software-1",
      project: "demo",
      kind: "software",
      title: "Verify a release checklist",
      requirements: "Prepare a release checklist with scope, verification, and rollback.",
      acceptance: "The checklist gives the reviewer all three items.",
      source_revision: "fixture-1"
    },
    %WorkOrder{
      id: "research-1",
      project: "demo",
      kind: "research",
      title: "Prepare a research brief outline",
      requirements: "Outline a brief that compares two workspace options.",
      acceptance: "The outline includes sources, comparison criteria, and open questions.",
      source_revision: "fixture-1"
    }
  ]

  @impl true
  def list(project), do: {:ok, Enum.map(@orders, &%{&1 | project: project})}

  @impl true
  def fetch(project, id) do
    case Enum.find(@orders, &(&1.id == id)) do
      nil -> {:error, :not_found}
      order -> {:ok, %{order | project: project}}
    end
  end
end
