defmodule Hancho.Adapters.Sources.Issue do
  @moduledoc false

  alias Hancho.Factory.WorkOrder

  def order(project, source, id, raw) do
    requirements = present(raw[:body]) || "No description was provided."

    %WorkOrder{
      id: id,
      project: project,
      kind: "software",
      source: source,
      source_url: raw[:url],
      title: present(raw[:title]) || "Untitled issue",
      requirements: requirements,
      acceptance: acceptance(requirements),
      source_revision: present(raw[:revision]) || digest(raw)
    }
  end

  defp acceptance(requirements) do
    pattern = ~r/^\#{1,6}\s+Acceptance(?: Criteria)?\s*\n(.*?)(?=^\#{1,6}\s|\z)/ims

    case Regex.run(pattern, requirements, capture: :all_but_first) do
      [section] -> present(section) || "Review the result against the work order requirements."
      nil -> "Review the result against the work order requirements."
    end
  end

  defp present(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      value -> value
    end
  end

  defp present(_value), do: nil

  defp digest(raw) do
    :crypto.hash(:sha256, :erlang.term_to_binary(raw, [:deterministic]))
    |> Base.encode16(case: :lower)
  end
end
