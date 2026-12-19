import React, { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  Background,
  Controls,
  Handle,
  MarkerType,
  Position,
  ReactFlow,
  type Connection,
  type Node,
  type NodeProps,
  type Viewport,
} from "@xyflow/react";
import "@xyflow/react/dist/style.css";
import "./flow_editor.css";

type Step = {
  id: string;
  kind: string;
  version: 1;
  note?: string;
  label?: string;
  details?: string;
};
type Wire = { id: string; source: string; target: string; kind: string };
type Graph = { version: 1; nodes: Step[]; edges: Wire[] };
type Point = { x: number; y: number };
type Layout = { positions: Record<string, Point>; viewport?: Viewport };
type Revision = { id: string; number: number; digest: string };
type Document = {
  id?: string;
  name: string;
  graph: Graph;
  layout: Layout;
  lock_version?: number;
  revisions?: Revision[];
  number?: number;
};
type Library = {
  drafts: { id: string; name: string }[];
  active_revision_id: string | null;
};
type Issue = { node?: string; field?: string; message: string };
type Status = {
  state: string;
  evidence?: { summary: string; artifact: string };
  outcome?: {
    decision: string;
    receipt?: string;
    evidence: { summary: string; artifact: string };
  };
};
type Card = Node<{ step: Step; problem: boolean }, "step">;

const labels: Record<string, string> = {
  input: "Work order",
  prepare: "Prepare evidence",
  note: "Evidence note",
  review: "Review",
  deliver: "Deliver outcome",
  output: "Output",
};
const descriptions: Record<string, string> = {
  input: "Hancho supplies the work order and run ID.",
  prepare: "Generate evidence for the admitted work order.",
  note: "Append a note to the incoming evidence.",
  review: "Wait for an operator to approve or reject.",
  deliver: "Record an outcome after approval.",
  output: "Return the decision, evidence, and receipt.",
};

function StepCard({ data, selected }: NodeProps<Card>) {
  const { step, problem } = data;
  return (
    <div
      className={`step-card step-${step.kind} ${selected ? "selected" : ""} ${problem ? "problem" : ""}`}
    >
      {step.kind !== "input" && (
        <Handle type="target" position={Position.Left} id="in" />
      )}
      {["note", "review"].includes(step.kind) && (
        <Handle type="target" position={Position.Top} id="after" />
      )}
      <span className="step-kind">
        {step.kind === "review"
          ? "Human decision"
          : step.kind === "note"
            ? "Action"
            : labels[step.kind]}
      </span>
      <strong>
        {step.kind === "note"
          ? step.note?.trim() || "Evidence note"
          : step.label || labels[step.kind]}
      </strong>
      {step.kind !== "output" && (
        <Handle type="source" position={Position.Right} id="out" />
      )}
      {["prepare", "note"].includes(step.kind) && (
        <Handle type="source" position={Position.Bottom} id="done" />
      )}
    </div>
  );
}

const root = document.getElementById("flow-editor");

const nodeTypes = { step: StepCard };

async function request<T>(
  path: string,
  method = "GET",
  body?: unknown,
): Promise<T> {
  const token =
    document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')
      ?.content || "";
  const response = await fetch(`${root?.dataset.apiBase}${path}`, {
    method,
    headers: {
      accept: "application/json",
      "content-type": "application/json",
      "x-csrf-token": token,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    cache: "no-store",
  });
  if (!response.ok) {
    const data = await response.json().catch(() => ({}));
    throw data.issues || [{ message: `Hancho returned ${response.status}.` }];
  }
  return response.json();
}

function Canvas({
  view,
  editable,
  selected,
  issues,
  onSelect,
  onMove,
  onViewport,
  onConnect,
  onRemove,
}: {
  view: Document;
  editable: boolean;
  selected: string;
  issues: Issue[];
  onSelect: (id: string) => void;
  onMove: (id: string, point: Point) => void;
  onViewport: (viewport: Viewport) => void;
  onConnect: (connection: Connection) => void;
  onRemove: (ids: string[]) => void;
}) {
  const [selectedEdge, selectEdge] = useState<string>();
  const doc = view.graph;
  const nodes: Card[] = doc.nodes.map((step, i) => ({
    id: step.id,
    type: "step",
    position: view.layout.positions[step.id] || {
      x: 40 + (i % 5) * 218,
      y: 120 + Math.floor(i / 5) * 112,
    },
    data: { step, problem: issues.some((issue) => issue.node === step.id) },
    selected: step.id === selected,
    deletable: false,
  }));
  const edges = doc.edges.map((wire) => ({
    id: wire.id,
    source: wire.source,
    target: wire.target,
    sourceHandle: wire.kind === "after" ? "done" : "out",
    targetHandle: wire.kind === "after" ? "after" : "in",
    label:
      wire.kind === "order_input"
        ? "order"
        : wire.kind === "reference"
          ? undefined
          : wire.kind,
    deletable: editable && ["evidence", "after"].includes(wire.kind),
    selected: selectedEdge === wire.id,
    markerEnd: { type: MarkerType.ArrowClosed },
    style: {
      stroke: wire.kind === "decision" ? "#b06a27" : "#52736e",
      strokeWidth: 1.6,
      strokeDasharray: ["after", "reference"].includes(wire.kind)
        ? "5 5"
        : undefined,
    },
  }));
  return (
    <ReactFlow
      nodes={nodes}
      edges={edges}
      nodeTypes={nodeTypes}
      minZoom={0.25}
      maxZoom={2}
      fitView={!view.layout.viewport}
      fitViewOptions={{ padding: 0.2 }}
      defaultViewport={view.layout.viewport}
      nodesDraggable={editable}
      nodesConnectable={editable}
      edgesReconnectable={false}
      onNodeClick={(_, node) => onSelect(node.id)}
      onNodesChange={(changes) =>
        changes.forEach((change) => {
          if (change.type === "position" && change.position && editable)
            onMove(change.id, change.position);
          if (change.type === "select" && change.selected) onSelect(change.id);
        })
      }
      onMoveEnd={(event, viewport) => {
        if (editable && event) onViewport(viewport);
      }}
      isValidConnection={(connection) =>
        editable && validConnection(doc, connection)
      }
      onConnect={onConnect}
      onEdgesChange={(changes) =>
        changes.forEach((change) => {
          if (change.type === "select") {
            selectEdge((current) =>
              change.selected
                ? change.id
                : current === change.id
                  ? undefined
                  : current,
            );
          }
        })
      }
      onEdgesDelete={(removed) => onRemove(removed.map((edge) => edge.id))}
      aria-label="Workflow canvas"
    >
      <Background color="#97b4a9" gap={22} />
      <Controls showInteractive={false} />
    </ReactFlow>
  );
}

function validConnection(
  graph: Graph,
  {
    source,
    target,
    sourceHandle,
    targetHandle,
  }: {
    source: string;
    target: string;
    sourceHandle?: string | null;
    targetHandle?: string | null;
  },
) {
  const from = graph.nodes.find((node) => node.id === source);
  const to = graph.nodes.find((node) => node.id === target);
  return (
    source !== target &&
    ["prepare", "note"].includes(from?.kind || "") &&
    ["note", "review"].includes(to?.kind || "") &&
    ((sourceHandle === "out" && targetHandle === "in") ||
      (sourceHandle === "done" && targetHandle === "after"))
  );
}

function Editor({ order }: { order?: string }) {
  const [library, setLibrary] = useState<Library>({
    drafts: [],
    active_revision_id: null,
  });
  const [view, setView] = useState<Document | null>(null);
  const [mode, setMode] = useState("built-in");
  const [selection, setSelection] = useState("review");
  const [name, setName] = useState("");
  const [issues, setIssues] = useState<Issue[]>([]);
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const [dirty, setDirty] = useState(false);
  const [run, setRun] = useState<Status | null>(null);
  const [draftId, setDraftId] = useState<string>();
  const [revisions, setRevisions] = useState<Revision[]>([]);
  const editable = mode === "draft";
  const step = view?.graph.nodes.find((node) => node.id === selection);
  const runPath = order ? `/runs/${encodeURIComponent(order)}` : "";

  async function execute(task: () => Promise<void>) {
    setBusy(true);
    setIssues([]);
    setMessage("");
    try {
      await task();
    } catch (err) {
      setIssues(
        Array.isArray(err)
          ? err
          : [{ message: "Hancho is unavailable. Try again." }],
      );
    } finally {
      setBusy(false);
    }
  }

  function show(doc: Document, nextMode: string) {
    setView(doc);
    setMode(nextMode);
    setSelection("review");
    setDirty(false);
  }

  async function loadRun() {
    const { run, revision } = await request<{
      run: Status;
      revision: Document | null;
    }>(runPath);
    setRun(run);
    show(revision || (await request<Document>("/built-in")), "run");
  }

  useEffect(() => {
    void execute(async () => {
      if (order) {
        await loadRun();
        return;
      }
      const [index, doc] = await Promise.all([
        request<Library>(""),
        request<Document>("/built-in"),
      ]);
      setLibrary(index);
      show(doc, "built-in");
    });
  }, [order]);

  useEffect(() => {
    if (run?.state !== "running") return;
    const timer = window.setTimeout(() => {
      void execute(loadRun);
    }, 1500);
    return () => window.clearTimeout(timer);
  }, [run]);

  function change(update: (doc: Document) => Document) {
    setView((doc) => doc && update(doc));
    setDirty(true);
    setMessage("");
    setIssues([]);
  }

  function openDraft(id: string) {
    return execute(async () => {
      const doc = await request<Document>(`/drafts/${id}`);
      setDraftId(id);
      setRevisions(doc.revisions || []);
      show(doc, "draft");
    });
  }

  function create(copy = false) {
    return execute(async () => {
      const doc = await request<Document>("/drafts", "POST", {
        name: name.trim(),
        source_id: copy ? draftId : undefined,
      });
      setLibrary(await request<Library>(""));
      setDraftId(doc.id);
      setRevisions([]);
      show(doc, "draft");
      setName("");
      setMessage("Draft created.");
    });
  }

  function addNote() {
    const node: Step = {
      id: `note-${crypto.randomUUID()}`,
      kind: "note",
      version: 1,
      note: "",
    };
    change((doc) => ({
      ...doc,
      graph: { ...doc.graph, nodes: [...doc.graph.nodes, node] },
      layout: {
        ...doc.layout,
        positions: {
          ...doc.layout.positions,
          [node.id]: { x: 320, y: 270 + (doc.graph.nodes.length - 5) * 55 },
        },
      },
    }));
    setSelection(node.id);
  }

  function removeStep(id: string) {
    change((doc) => {
      const positions = { ...doc.layout.positions };
      delete positions[id];
      return {
        ...doc,
        graph: {
          ...doc.graph,
          nodes: doc.graph.nodes.filter((node) => node.id !== id),
          edges: doc.graph.edges.filter(
            (edge) => edge.source !== id && edge.target !== id,
          ),
        },
        layout: { ...doc.layout, positions },
      };
    });
    setSelection("review");
  }

  function bindEvidence(target: string, source: string) {
    change((doc) => {
      const edges = doc.graph.edges.filter(
        (edge) => edge.kind !== "evidence" || edge.target !== target,
      );
      if (source)
        edges.push({
          id: `evidence-${target}`,
          source,
          target,
          kind: "evidence",
        });
      return { ...doc, graph: { ...doc.graph, edges } };
    });
  }

  function connect(connection: Connection) {
    if (!view || !validConnection(view.graph, connection)) return;
    if (connection.targetHandle === "in")
      return bindEvidence(connection.target, connection.source);

    const wire = {
      id: `after-${connection.source}-${connection.target}`,
      kind: "after",
      source: connection.source,
      target: connection.target,
    };
    if (!view.graph.edges.some((edge) => edge.id === wire.id)) {
      change((doc) => ({
        ...doc,
        graph: { ...doc.graph, edges: [...doc.graph.edges, wire] },
      }));
    }
  }

  function save(doc: Document) {
    return execute(async () => {
      const saved = await request<Document>(`/drafts/${doc.id}`, "PUT", {
        graph: doc.graph,
        layout: doc.layout,
        lock_version: doc.lock_version,
      });
      setView(saved);
      setDirty(false);
      setMessage("Draft saved.");
    });
  }

  function validate(doc: Document) {
    return execute(async () => {
      await request(`/drafts/${doc.id}/validate`, "POST", { graph: doc.graph });
      setMessage("Flow is valid.");
    });
  }

  function publish(doc: Document) {
    return execute(async () => {
      const { revision, lock_version } = await request<{
        revision: Revision;
        lock_version: number;
      }>(`/drafts/${doc.id}/publish`, "POST", {
        lock_version: doc.lock_version,
      });
      setView({ ...doc, lock_version });
      setRevisions((list) => [revision, ...list]);
      setMessage(`Revision ${revision.number} published.`);
    });
  }

  function activate(id: string | null, number?: number) {
    return execute(async () => {
      const { active_revision_id } = await request<Library>("/active", "PUT", {
        revision_id: id,
      });
      setLibrary((current) => ({ ...current, active_revision_id }));
      setMessage(
        number
          ? `Revision ${number} is the project default.`
          : "The built-in flow is the project default.",
      );
    });
  }

  function inspectRevision(id: string) {
    return execute(async () =>
      show(await request<Document>(`/revisions/${id}`), "revision"),
    );
  }

  function review(decision: string) {
    return execute(async () => {
      await request(`${runPath}/review`, "POST", { decision });
      await loadRun();
    });
  }

  const evidence = run?.evidence || run?.outcome?.evidence;
  const currentWire = view?.graph.edges.find(
    (edge) => edge.kind === "evidence" && edge.target === step?.id,
  );
  return (
    <div className="studio">
      <header className="studio-header">
        <a href={root?.dataset.projectPath}>Hancho</a>
        <span>/</span>
        <a href={root?.dataset.projectPath}>{root?.dataset.projectName}</a>
        <span>/</span>
        <a href={root?.dataset.flowPath}>Flows</a>
        {order && (
          <>
            <span>/</span>
            <strong>Run</strong>
          </>
        )}
      </header>
      <section className="studio-title">
        <div>
          <h1>{order ? "Flow run" : "Jido Flow Editor"}</h1>
          {view && (
            <p>
              {view.name}
              {view.number && ` · Revision ${view.number}`}
              {dirty && " · Unsaved changes"}
            </p>
          )}
        </div>
        {editable && view && (
          <div className="studio-actions">
            <button
              type="button"
              disabled={busy || !dirty}
              onClick={() => void save(view)}
            >
              Save draft
            </button>
            <button
              type="button"
              disabled={busy}
              onClick={() => void validate(view)}
            >
              Validate
            </button>
            <button
              className="primary"
              type="button"
              disabled={busy || dirty}
              onClick={() => void publish(view)}
            >
              Publish revision
            </button>
          </div>
        )}
      </section>
      {message && (
        <p className="flow-message" role="status">
          {message}
        </p>
      )}
      {issues.length > 0 && (
        <ul className="flow-errors" role="alert">
          {issues.map((issue, i) => (
            <li key={i}>
              {issue.node && (
                <button type="button" onClick={() => setSelection(issue.node!)}>
                  Inspect{" "}
                  {view?.graph.nodes.find((node) => node.id === issue.node)
                    ?.kind === "note"
                    ? "evidence note"
                    : issue.node}
                </button>
              )}
              {issue.message}
            </li>
          ))}
        </ul>
      )}
      <div className={`studio-body ${order ? "run-body" : ""}`}>
        {!order && (
          <aside className="studio-pane flow-list" aria-label="Flow library">
            <h2>Library</h2>
            <button
              type="button"
              disabled={busy || dirty}
              onClick={() =>
                void execute(async () => {
                  setDraftId(undefined);
                  setRevisions([]);
                  show(await request<Document>("/built-in"), "built-in");
                })
              }
            >
              Built-in work order
            </button>
            {library.drafts.map((draft) => (
              <button
                type="button"
                key={draft.id}
                aria-current={draft.id === draftId ? "true" : undefined}
                disabled={busy || dirty}
                onClick={() => void openDraft(draft.id)}
              >
                {draft.name}
              </button>
            ))}
            <label htmlFor="flow-name">Flow name</label>
            <input
              id="flow-name"
              value={name}
              maxLength={80}
              onChange={(event) => setName(event.target.value)}
              placeholder="Release review"
            />
            <button
              type="button"
              disabled={busy || dirty || !name.trim()}
              onClick={() => void create()}
            >
              Create from template
            </button>
            {draftId && (
              <button
                type="button"
                disabled={busy || dirty || !name.trim()}
                onClick={() => void create(true)}
              >
                Duplicate saved draft
              </button>
            )}
            {revisions.length > 0 && (
              <section className="flow-revisions">
                <h2>Published revisions</h2>
                {revisions.map((revision) => (
                  <div key={revision.id}>
                    <button
                      type="button"
                      disabled={busy || dirty}
                      onClick={() => void inspectRevision(revision.id)}
                    >
                      Revision {revision.number}
                    </button>
                    {library.active_revision_id === revision.id ? (
                      <span className="revision-state">Project default</span>
                    ) : (
                      <button
                        type="button"
                        disabled={busy || dirty}
                        onClick={() =>
                          void activate(revision.id, revision.number)
                        }
                        aria-label={`Set revision ${revision.number} as project default`}
                      >
                        Set as default
                      </button>
                    )}
                  </div>
                ))}
              </section>
            )}
            {library.active_revision_id && (
              <button
                type="button"
                disabled={busy || dirty}
                onClick={() => void activate(null)}
              >
                Use built-in default
              </button>
            )}
            {dirty && draftId && (
              <button
                type="button"
                disabled={busy}
                onClick={() => void openDraft(draftId)}
              >
                Discard unsaved changes
              </button>
            )}
          </aside>
        )}
        <section className="flow-canvas" aria-label="Flow graph">
          {view ? (
            <Canvas
              key={`${mode}-${view.id || "built-in"}`}
              view={view}
              editable={editable && !busy}
              selected={selection}
              issues={issues}
              onSelect={setSelection}
              onConnect={connect}
              onMove={(id, point) =>
                change((doc) => ({
                  ...doc,
                  layout: {
                    ...doc.layout,
                    positions: { ...doc.layout.positions, [id]: point },
                  },
                }))
              }
              onViewport={(viewport) =>
                change((doc) => ({
                  ...doc,
                  layout: { ...doc.layout, viewport },
                }))
              }
              onRemove={(ids) =>
                change((doc) => ({
                  ...doc,
                  graph: {
                    ...doc.graph,
                    edges: doc.graph.edges.filter(
                      (edge) => !ids.includes(edge.id),
                    ),
                  },
                }))
              }
            />
          ) : (
            <p>Loading flow…</p>
          )}
        </section>
        <aside
          className="studio-pane"
          aria-label={order ? "Run details" : "Step inspector"}
        >
          {run && (
            <section className="run-review">
              <h2>
                {run.state === "waiting"
                  ? "Waiting for review"
                  : run.state === "completed"
                    ? "Completed"
                    : run.state}
              </h2>
              {evidence && (
                <>
                  <h3>{evidence.summary}</h3>
                  <p className="run-evidence">{evidence.artifact}</p>
                </>
              )}
              {run.state === "waiting" && (
                <div className="studio-actions">
                  <button
                    className="primary"
                    type="button"
                    disabled={busy}
                    onClick={() => void review("approve")}
                  >
                    Approve
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void review("reject")}
                  >
                    Reject
                  </button>
                </div>
              )}
              {run.outcome?.receipt && (
                <a
                  className="receipt-link"
                  href={`${root?.dataset.apiBase}${runPath}/receipt`}
                >
                  Open receipt
                </a>
              )}
              {run.outcome?.decision === "reject" && <p>Rejected</p>}
            </section>
          )}
          {editable && (
            <div className="palette">
              <h2>Actions</h2>
              <button
                type="button"
                disabled={busy || (view?.graph.nodes.length || 0) >= 32}
                onClick={addNote}
              >
                Add evidence note
              </button>
            </div>
          )}
          {view && (
            <>
              <label htmlFor="inspect-step">Inspect step</label>
              <select
                id="inspect-step"
                value={selection}
                onChange={(event) => setSelection(event.target.value)}
              >
                {view.graph.nodes.map((node, i) => (
                  <option key={node.id} value={node.id}>
                    {labels[node.kind]}
                    {node.kind === "note" ? ` ${i - 4}` : ""}
                  </option>
                ))}
              </select>
            </>
          )}
          {step && (
            <section className="step-inspector">
              <h2>{labels[step.kind]}</h2>
              <p>{descriptions[step.kind]}</p>
              {(step.details || step.kind === "review") && (
                <pre>{step.details || "hancho.review.decided"}</pre>
              )}
              {step.kind === "note" && (
                <>
                  <label htmlFor="evidence-note">Note text</label>
                  <textarea
                    id="evidence-note"
                    maxLength={512}
                    disabled={!editable || busy}
                    value={step.note || ""}
                    onChange={(event) => {
                      const note = event.target.value;
                      change((doc) => ({
                        ...doc,
                        graph: {
                          ...doc.graph,
                          nodes: doc.graph.nodes.map((node) =>
                            node.id === step.id ? { ...node, note } : node,
                          ),
                        },
                      }));
                    }}
                  />
                </>
              )}
              {editable && ["review", "note"].includes(step.kind) && (
                <>
                  <label htmlFor="evidence-source">Evidence input</label>
                  <select
                    id="evidence-source"
                    disabled={busy}
                    value={currentWire?.source || ""}
                    onChange={(event) =>
                      bindEvidence(step.id, event.target.value)
                    }
                  >
                    <option value="">Choose an input</option>
                    {view?.graph.nodes
                      .filter(
                        (node) =>
                          node.id !== step.id &&
                          ["prepare", "note"].includes(node.kind),
                      )
                      .map((node) => (
                        <option key={node.id} value={node.id}>
                          {node.note || labels[node.kind]}
                        </option>
                      ))}
                  </select>
                </>
              )}
              {editable && step.kind === "note" && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => removeStep(step.id)}
                >
                  Remove step
                </button>
              )}
            </section>
          )}
        </aside>
      </div>
    </div>
  );
}

if (root) createRoot(root).render(<Editor order={root.dataset.orderId} />);
