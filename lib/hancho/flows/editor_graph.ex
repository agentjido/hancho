defmodule Hancho.Flows.EditorGraph do
  @moduledoc "Validates and lowers the editor's work-order graph to portable Jido Flow data."

  alias Hancho.Flows.EditorActions
  alias Hancho.Flows.EditorActions.{Deliver, Note, Prepare}
  alias Jido.Flow
  alias Jido.Flow.Ref

  @anchors [
    {"input", "input", "Work order"},
    {"prepare", "prepare", "Prepare evidence"},
    {"review", "review", "Review"},
    {"deliver", "deliver", "Deliver outcome"},
    {"output", "output", "Output"}
  ]
  @fixed_edges [
    %{"id" => "order", "source" => "input", "target" => "prepare", "kind" => "order_input"},
    %{"id" => "decision", "source" => "review", "target" => "deliver", "kind" => "decision"},
    %{"id" => "result", "source" => "deliver", "target" => "output", "kind" => "result"}
  ]
  @max_nodes 32

  def template do
    nodes =
      for {id, kind, _label} <- @anchors do
        %{"id" => id, "kind" => kind, "version" => 1}
      end

    %{
      "version" => 1,
      "nodes" => nodes,
      "edges" =>
        @fixed_edges ++
          [
            %{
              "id" => "prepare-review",
              "source" => "prepare",
              "target" => "review",
              "kind" => "evidence"
            }
          ]
    }
  end

  def layout(%{"nodes" => nodes}) do
    positions =
      nodes
      |> Enum.with_index()
      |> Map.new(fn {%{"id" => id}, i} ->
        {id, %{x: 40 + rem(i, 5) * 218, y: 120 + div(i, 5) * 112}}
      end)

    %{"positions" => positions}
  end

  def built_in do
    {:ok, definition} = Flow.explain(Hancho.Flows.WorkOrder.flow())

    nodes =
      Enum.map(@anchors, fn {id, kind, label} ->
        details =
          case Enum.find(definition.components, &(&1.name == id)) do
            %{kind: :wait, options: options} ->
              options |> Enum.map(& &1.event) |> Enum.join(", ")

            %{call: call} ->
              call.params |> inspect(pretty: true) |> String.replace("Jido.Flow.Ref", "Ref")

            _ ->
              if kind == "input", do: "order, run_id", else: "Result of Deliver outcome"
          end

        %{id: id, kind: kind, version: 1, label: label, details: details}
      end)

    # Only the evidence edge is editable in this template. The remaining
    # compiled dependencies are inspection edges.
    edges =
      for {target, deps} <- definition.dependencies,
          source <- deps.effective,
          {source, target} not in [{"prepare", "review"}, {"review", "deliver"}] do
        %{id: "ref-#{source}-#{target}", source: source, target: target, kind: "reference"}
      end

    %{version: 1, nodes: nodes, edges: template()["edges"] ++ edges}
  end

  def draft(graph, layout) when is_map(graph) and is_map(layout) do
    with {:ok, nodes, edges} <- shape(graph),
         :ok <- validate_layout(layout, Map.keys(nodes)) do
      {:ok, %{"version" => 1, "nodes" => graph["nodes"], "edges" => edges}}
    end
  end

  def draft(_, _), do: issue(nil, "graph", "Expected a graph and layout.")

  def publish(name, graph) do
    with {:ok, nodes, edges} <- shape(graph),
         {:ok, inputs} <- evidence_inputs(nodes, edges),
         components <- components(nodes, inputs, edges),
         {:ok, flow} <-
           Flow.new(%{
             name: name,
             schema: EditorActions.input_schema(),
             output_schema: EditorActions.output_schema(),
             components: components,
             output: Ref.result("deliver")
           }),
         {:ok, _} <- Jido.Exec.compile(flow, []),
         :ok <- complete_path(inputs, Map.keys(nodes)),
         {:ok, identity} <- Flow.semantic_identity(flow),
         {:ok, payload} <- Jido.Codec.encode_json(flow, codec_options()),
         {:ok, ^flow} <- Jido.Codec.decode_json(payload, codec_options()) do
      {:ok, %{payload: payload, digest: identity.digest}}
    else
      {:error, [%{node: _, field: _, message: _} | _]} = error ->
        error

      {:error, error} when is_exception(error) ->
        path = get_in(Map.from_struct(error), [:details, :path])
        node = if is_list(path), do: Enum.find(path, &is_binary/1)
        issue(node, "graph", Exception.message(error))

      _ ->
        issue(nil, "graph", "Jido could not validate and restore the definition.")
    end
  end

  def load(payload, digest) do
    with {:ok, flow} <- Jido.Codec.decode_json(payload, codec_options()),
         {:ok, %{digest: ^digest}} <- Flow.semantic_identity(flow),
         {:ok, _} <- Jido.Exec.compile(flow, []) do
      {:ok, flow}
    else
      _ -> {:error, :flow_revision_unavailable}
    end
  end

  defp shape(%{"version" => 1, "nodes" => nodes, "edges" => edges})
       when is_list(nodes) and length(nodes) <= @max_nodes and is_list(edges) and
              length(edges) <= 96 do
    with true <- Enum.all?(nodes, &valid_node?/1),
         indexed <- Map.new(nodes, &{&1["id"], &1}),
         true <- map_size(indexed) == length(nodes),
         true <-
           Enum.all?(@anchors, fn {id, kind, _} -> match?(%{"kind" => ^kind}, indexed[id]) end),
         true <- Enum.all?(edges, &valid_edge?(&1, indexed)),
         true <- length(Enum.uniq_by(edges, & &1["id"])) == length(edges),
         true <- Enum.all?(@fixed_edges, &(&1 in edges)) do
      {:ok, indexed, edges}
    else
      _ -> issue(nil, "graph", "Check the node types, identifiers, and protected connections.")
    end
  end

  defp shape(_), do: issue(nil, "graph", "Expected a version 1 graph with at most 32 steps.")

  defp valid_node?(%{"id" => id, "kind" => "note", "version" => 1, "note" => note} = node)
       when is_binary(id) and is_binary(note) and byte_size(note) <= 512 do
    map_size(node) == 4 and Regex.match?(~r/\Anote-[a-z0-9-]{1,48}\z/, id)
  end

  defp valid_node?(%{"id" => id, "kind" => kind, "version" => 1} = node) do
    map_size(node) == 3 and
      Enum.any?(@anchors, fn {key, type, _} -> key == id and type == kind end)
  end

  defp valid_node?(_), do: false

  defp valid_edge?(edge, _) when edge in @fixed_edges, do: true

  defp valid_edge?(%{"id" => id, "source" => from, "target" => to, "kind" => kind} = edge, nodes)
       when is_binary(id) and byte_size(id) in 1..140 and is_binary(from) and is_binary(to) do
    map_size(edge) == 4 and from != to and
      case kind do
        "evidence" ->
          nodes[from]["kind"] in ["prepare", "note"] and nodes[to]["kind"] in ["note", "review"]

        "after" ->
          nodes[from]["kind"] in ["prepare", "note"] and nodes[to]["kind"] in ["note", "review"]

        _ ->
          false
      end
  end

  defp valid_edge?(_, _), do: false

  defp validate_layout(%{"positions" => positions} = layout, ids) when is_map(positions) do
    points_ok =
      Enum.all?(positions, fn
        {id, %{"x" => x, "y" => y} = point} ->
          id in ids and map_size(point) == 2 and coordinate?(x) and coordinate?(y)

        _ ->
          false
      end)

    viewport_ok =
      case Map.get(layout, "viewport") do
        nil ->
          true

        %{"x" => x, "y" => y, "zoom" => zoom} = viewport ->
          map_size(viewport) == 3 and coordinate?(x) and coordinate?(y) and is_number(zoom) and
            zoom > 0 and zoom <= 4

        _ ->
          false
      end

    if map_size(layout) <= 2 and points_ok and viewport_ok,
      do: :ok,
      else: issue(nil, "layout", "The saved canvas position is invalid.")
  end

  defp validate_layout(_, _), do: issue(nil, "layout", "Expected canvas positions.")
  defp coordinate?(value), do: is_number(value) and abs(value) <= 100_000

  defp evidence_inputs(nodes, edges) do
    targets = ["review" | for({id, %{"kind" => "note"}} <- nodes, do: id)]

    Enum.reduce_while(targets, {:ok, %{}}, fn id, {:ok, inputs} ->
      matching =
        for %{"kind" => "evidence", "target" => ^id, "source" => source} <- edges, do: source

      case matching do
        [source] ->
          if nodes[id]["kind"] == "note" and String.trim(nodes[id]["note"]) == "",
            do: {:halt, issue(id, "note", "Enter an evidence note.")},
            else: {:cont, {:ok, Map.put(inputs, id, source)}}

        _ ->
          {:halt, issue(id, "evidence", "Connect exactly one evidence input.")}
      end
    end)
  end

  defp complete_path(inputs, nodes) do
    path = Stream.iterate("review", &Map.get(inputs, &1)) |> Enum.take(map_size(inputs) + 1)

    case Enum.find(nodes, &(String.starts_with?(&1, "note-") and &1 not in path)) do
      nil -> :ok
      id -> issue(id, "evidence", "Connect this step to the review evidence path.")
    end
  end

  defp components(nodes, inputs, edges) do
    evidence = Ref.result(inputs["review"])

    notes =
      for {id, %{"kind" => "note", "note" => note}} <- nodes do
        %{
          kind: :step,
          name: id,
          action: Note,
          needs: needs(edges, id),
          params: %{evidence: Ref.result(inputs[id]), note: note}
        }
      end

    [
      %{
        kind: :step,
        name: "prepare",
        action: Prepare,
        params: %{order: Ref.input(:order), run_id: Ref.input(:run_id)}
      },
      %{
        kind: :await,
        name: "review",
        event: "hancho.review.decided",
        needs: needs(edges, "review"),
        match: %{run_id: Ref.input(:run_id), evidence: evidence}
      },
      %{
        kind: :step,
        name: "deliver",
        action: Deliver,
        params: %{
          order: Ref.input(:order),
          run_id: Ref.input(:run_id),
          evidence: evidence,
          decision: Ref.result("review", :decision)
        }
      }
      | notes
    ]
  end

  defp needs(edges, id),
    do: for(%{"kind" => "after", "target" => ^id, "source" => source} <- edges, do: source)

  defp codec_options do
    targets = %{
      {"hancho/prepare-sample", 1} => Prepare,
      {"hancho/evidence-note", 1} => Note,
      {"hancho/deliver-sample", 1} => Deliver,
      {"hancho/work-order-input", 1} => EditorActions.input_schema(),
      {"hancho/work-order-output", 1} => EditorActions.output_schema()
    }

    keys = Map.new([:order, :run_id, :evidence, :note, :decision], &{{"hancho/key/#{&1}", 1}, &1})
    catalog = Jido.Catalog.from_targets!(__MODULE__, :hancho, Map.merge(targets, keys))
    [codec: Jido.Flow.Codec, catalog: catalog]
  end

  defp issue(node, field, message), do: {:error, [%{node: node, field: field, message: message}]}
end
