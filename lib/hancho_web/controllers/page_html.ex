defmodule HanchoWeb.PageHTML do
  @moduledoc """
  This module contains pages rendered by PageController.

  See the `page_html` directory for all templates available.
  """
  use HanchoWeb, :html
  alias Jidoka.UI

  @summary_length 135
  @lanes [
    {:ready, "Ready", "No work ready"},
    {:active, "In progress", "No work in progress"},
    {:review, "Needs review", "No reviews waiting"},
    {:done, "Done", "No finished work"},
    {:attention, "Needs attention", nil}
  ]

  defp lanes(items) do
    grouped = Enum.group_by(items, fn {_order, run} -> lane(run.state) end)

    for {id, title, empty} <- @lanes, id != :attention or Map.has_key?(grouped, id) do
      %{id: id, title: title, empty: empty, items: Map.get(grouped, id, [])}
    end
  end

  defp lane(:new), do: :ready
  defp lane(state) when state in [:ready, :running], do: :active
  defp lane(:waiting), do: :review
  defp lane(:completed), do: :done
  defp lane(_), do: :attention

  defp order_count(1), do: "1 work order"
  defp order_count(count), do: "#{count} work orders"

  defp kinds, do: [{"", "All work"}, {"software", "Software"}, {"research", "Research"}]

  defp long_requirements?(text), do: String.length(text) > @summary_length

  defp summarize_requirements(text) do
    if long_requirements?(text), do: String.slice(text, 0, @summary_length) <> "…", else: text
  end

  defp filter_path(project, kind, query) do
    params = Enum.reject([kind: kind, q: query], fn {_, value} -> value == "" end)
    ~p"/projects/#{project}?#{params}"
  end

  defp source_label("github"), do: "GitHub Issues"
  defp source_label("linear"), do: "Linear"
  defp source_label("beadwork"), do: "Beadwork"
  defp source_label(source) when source in ["sample", nil], do: "Sample work"
  defp source_label(source), do: source

  attr :order, :map, required: true
  attr :run, :map, required: true
  attr :flow_editor, :boolean, required: true

  def order_card(assigns)

  attr :projects, :list, required: true
  attr :current, :string, default: nil
  attr :manage_projects, :boolean, required: true

  def project_sidebar(assigns)

  embed_templates "page_html/*"
end
