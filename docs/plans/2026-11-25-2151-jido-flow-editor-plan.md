---
title: Jido Flow Editor for Hancho
type: implementation-plan
date: 2026-11-25
last_reviewed: 2026-11-25
artifact_contract: kata-plan/v1
artifact_readiness: implementation-ready
domain: software
execution: code
product_contract_source: direct-request
---

# Jido Flow Editor for Hancho

## Goal Capsule

- **Objective**. Open the current work-order Flow, create and edit a new Flow, and run a Hancho work order against a published revision.
- **Means**. Mount a React Flow editor in Phoenix. Store drafts and revisions in Ash. Compile published definitions to Jido Flow data and execute them through Hancho.
- **Authority**. This document plans local implementation. Implementation and any live Codex runs require a separate work request.
- **Stop conditions**. Stop the runtime integration if the pinned Jido release cannot restore a stored Flow or if an authored graph can bypass review.
- **Next executor**. A Hancho implementer, starting with the runtime proof and the read-only viewer.

## Product Contract

### Summary

Add a Jido Flow Editor to Hancho. The same canvas shows an existing definition, edits a draft, and shows the definition used by a specific run.

### Problem Frame

Hancho can run and review work orders. Changing the sequence requires an Elixir change. A graph that only draws the sequence would leave the operator dependent on source edits.

### Actors

- A Hancho operator opens, creates, edits, validates, and selects a Flow for the demo project.
- The operator acts as reviewer through the existing review action.
- The Project agent loads work and the Foreman admits it. The Flow determines how the admitted work proceeds.

### Requirements

| ID | Requirement |
|---|---|
| R1 | View the existing work-order Flow and inspect its steps, input bindings, review wait, and output. |
| R2 | Create a Flow from a template or duplicate a stored Flow. Edit its supported steps, parameters, and connections. Save and reopen the draft with its layout. |
| R3 | Validate the draft, show errors at the relevant node or field, publish an immutable revision, and select that revision for future work orders. |
| R4 | Start a work order through Hancho, observe the exact revision and its run state, and approve or reject through the factory. |
| R5 | Preserve the definition used by an admitted run across later edits, activation, retry, and restart. Preserve the existing approval boundary and support existing runs. |

### Key Flows

1. Open **Flows**, select the built-in work-order Flow, and inspect the path from Prepare to Review to Deliver.
2. Create a Flow from the **Reviewable work order** template. Add an evidence note step, connect its output to Review, and save the draft. Validate, publish, and select it as the demo project default.
3. Start a sample work order in the existing factory. Open its run view to see the pinned revision and review wait. Approve it and open the receipt. Run the reject path with a second fixture.

### Acceptance Examples

- A stale editor tab gets a conflict when it tries to overwrite a more recent draft.
- Removing a required input binding identifies the target field and blocks publication.
- A run that started on revision 1 waits at Review. The operator activates revision 2 and restarts Hancho. The waiting run still uses revision 1. A new order uses revision 2.
- Rejection creates a review record and finishes the run. The outcome sink call count is zero. Approval calls the sink once for a repeated approval of the same run.

### Success Criteria

An operator completes the edit-to-run path in the browser. The run page and Ash record agree on the revision. An observable change to the evidence confirms that the edited graph executed. The factory still runs the built-in workflow when it has no project default.

### Scope Boundaries

The first release covers trusted local development and the existing demo project. It offers a work-order template with one review wait and a small Action palette. Later releases can add generic waits, branches, loops, subflows, YAML import, live step history, and a shared editor for other Jido hosts.

### Key Decisions

Use React Flow directly for the canvas. Keep the editor inside Hancho for the first release. Prove the full path with deterministic sample work and local receipts.

### Rejected Alternatives

A diagram-only release leaves authoring unproved. A standalone editor introduces a host API before Hancho has proved the data and runtime contracts.

### Dependencies

Phoenix, Ash with SQLite, the installed Jido 3.0.0-beta.3 release, a JavaScript asset build, and React Flow v12 under `@xyflow/react`.

### Outstanding Questions

No decision blocks the local release. The owner can choose when to permit a live Codex pilot after the Hancho release.

### Sources

- The Hancho request and current factory behavior. [Hancho README](../../README.md)
- React Flow supports controlled graph state and named connection handles. [Adding Interactivity](https://reactflow.dev/learn/concepts/adding-interactivity) · [Handles](https://reactflow.dev/learn/customization/handles)

## Planning Contract

### Product Contract Preservation

The plan covers view, edit, create, and run. The first release limits the palette to the behavior that the current Hancho review and journal can support.

### Current System

- Phoenix posts start, resume, and review to `Hancho.Factory`. The factory uses the Coordinator, Project, and Foreman and starts the compiled `Hancho.Flows.WorkOrder` directly. Run IDs are stable per order and project. [Router](../../lib/hancho_web/router.ex) · [Factory](../../lib/hancho/factory.ex)
- Prepare calls the configured executor. The Flow waits for `hancho.review.decided`. Deliver calls the outcome sink on approval. The Factory and Ash journal expect one review with an evidence summary and artifact. The Ash Run has a workflow name. Jido owns the execution checkpoint. [Work-order Flow](../../lib/hancho/flows/work_order.ex) · [Run resource](../../lib/hancho/execution/run.ex) · [Ash journal](../../lib/hancho/adapters/ash_journal.ex)
- The existing live test uses Beadwork, Harness, and Realm through the factory ports. Hancho v1's `implement.yaml` has roles, artifacts, retry rules, and delivery steps that can inform later palette work. [Codex test](../../test/hancho/codex_factory_test.exs) · [Legacy YAML](https://github.com/agentjido/hancho/blob/release/v1/priv/workflows/implement.yaml)

### Target System

```mermaid
flowchart LR
  A["React Flow editor"] --> B["Phoenix Flow API"]
  B --> C["Ash draft and published revision"]
  B --> D["Jido validation and Codec"]
  E["Work source"] --> F["Hancho Factory and Foreman"]
  C --> F
  F --> G["Jido Durable Flow"]
  G --> H["Executor port"]
  G --> I["Review signal"]
  I --> J["Outcome port"]
  G --> K["Run view and Ash journal"]
```

The editor offers a flow list, canvas, palette, and selected-node inspector. Input and output handles reflect Action fields. Data edges bind Flow inputs or Action results. Order edges add explicit Jido dependencies. The operator can move nodes with the keyboard and choose an input source in the inspector without dragging. Saving a draft, publishing a revision, and selecting a project default are separate actions.

### Key Technical Decisions

- **KTD1 · Jido defines execution**. Lower a small, versioned authoring document into `Jido.Flow.new/1`. Run Jido validation and `Jido.Exec.compile/2` without executing work. Publish with `Jido.Codec` and an explicit `Jido.Catalog`. Keep React Flow positions and viewport in layout data. This avoids making browser state or generated Elixir part of the runtime contract. Applies to R1–R3 and U1–U4.
- **KTD2 · Use a constrained Action palette**. The first template has Input, Prepare Evidence, Review, Deliver Outcome, and Output. The operator can add optional Actions such as Add Evidence Note before Review. Review consumes the exact evidence that Deliver receives. The host supplies the run ID and decision signal. A guarded delivery Action accepts the decision from the review wait only. The server validates these bindings at publication. Named, typed Actions wrap the existing ports. The Catalog exposes versioned IDs, with an allow-list of required schemas and atoms. The request supplies no module names, code, shell commands, filesystem paths, or adapter selection fields. Applies to R2–R5 and U1, U3–U5.
- **KTD3 · Pin the published revision at admission**. Save the revision ID with the order snapshot and run record in one Ash transaction. Store the Codec document, graph digest, and versioned Action references with the revision. A graph digest checks the definition. Action versions and the stored execution profile identify the behavior behind it. Existing runs retain their legacy dispatch. A retry before the first checkpoint reloads the pinned revision. Jido handles resume after a checkpoint and applies its executable fingerprint checks. Resolving the current project default on every resume would break this guarantee. Applies to R3–R5 and U1, U4–U6.
- **KTD4 · Display the definition that ran**. Project built-in Flows with `flow/0`, `Jido.Flow.explain/1`, and dependency information. Show generated inline Actions as inspectable steps. Offer a separate editable template with named Actions. For a stored run, show its pinned graph, durable state and addressed wait, plus the available review and receipt. Use status polling while running. Step-level replay requires persisted or attributable events and is a later slice. Applies to R1, R4–R5 and U2, U5–U6.
- **KTD5 · Use the current Phoenix host and its local trust boundary**. Mount a TypeScript React page at `/flows` and serve its built assets from Phoenix. Use same-origin session and CSRF checks on writes. Enable the editor only through a local development and test flag. Use the existing sample executor and outcome sink for authored runs in the first release, with their profile pinned at admission. The Factory remains the entry point. A future Codex profile can use Harness and Realm through the same ports after a separate local pilot. Applies to R1–R5 and U2–U6.

### System Boundaries and Change Surface

| Surface | Planned contract | Compatibility or failure behavior |
|---|---|---|
| Browser and assets | Render controlled React Flow `nodes` and `edges` from the graph and layout. Use custom nodes and handles, and use React Flow change events to update editor state. A small npm package builds the editor bundle into Phoenix's asset path. | Lock frontend dependencies. Keep loading, empty, validation, save conflict, and API error states visible. Leave the existing factory page build independent. |
| Editor API | List, load, create, save draft, validate, publish, set project default, and read run. Expose a versioned graph with stable node and port IDs. Bind data edges to input or result references and order edges to `needs`. | Save structurally valid drafts even with disconnected steps. Validate required ports, types, cycles, limits, scope, and approval bindings before publish. Use 409 for stale writes and 422 for validation errors with node ID and field path. |
| Ash | A Flow resource owns its draft graph, layout, and lock version. A FlowRevision resource stores immutable versioned graphs, layout snapshots, and Codec payloads. A project binding points at a published revision. Add nullable revision and execution profile fields to Run. | Unique Flow key within the project and unique revision number within a Flow. Publish and advance the draft version atomically. Restrict deletion of published revisions or Action versions referenced by runs. Old rows continue on the legacy path. |
| Factory and journal | The project default is read for a new order. The journal stores the selected reference and approved execution profile at first admission. On retry it returns the prior selection. | Reject bad definitions before reserving where possible. Release a reservation on a confirmed pre-start failure. Preserve recovery state if it is unclear whether a checkpoint was written. Keep one run per order and one Foreman slot. |
| Actions and waits | Each published Flow uses the same work-order input and the outcome shape that `Hancho.Factory` and Ash expect. The sole wait uses the server-defined review event and match data. | The browser submits a decision through Hancho. The server addresses the current wait. Keep delivery idempotent by run ID because an interrupted step can repeat. Keep secrets and provider details on the server. |

The authoring document contains a schema version, nodes with stable IDs and versioned Action references, literal parameters, and edges with endpoint IDs and handle names. The output node names the result to return. Store node positions and viewport under a separate layout field. Phoenix returns the graph, layout, draft lock version, and diagnostics. The runtime reads the published Codec payload. It receives `order` and `run_id` from Hancho and returns the decision, evidence, and receipt when applicable.

The template has one protected Prepare, Review, Deliver, and Output node. The author can add or remove optional Actions on the evidence path. The server checks that Publish preserves the protected nodes, the binding from Review to the Deliver decision, and the binding from Deliver to the final output. A draft cannot set the run ID or the review decision as a literal. Treat the browser's connection validation as immediate feedback and enforce these rules again on the server.

### Implementation Units

#### U1 · Prove a data-defined Hancho Flow

- **Requirements and dependencies**. R2, R3, R5. None.
- **Surfaces and direction**. Add the versioned Action catalog, explicit workflow input/output contracts, graph-to-Flow compiler, and a guarded delivery Action. Use the existing executor and sink interfaces. Preserve the built-in module for compatibility.
- **Verification and completion**. In an isolated ExUnit fixture, compile and encode the template, decode it, and start it with `Jido.Durable`. Restart while it waits and submit both review decisions on separate runs. Assert the selected Action version, matching identity, correct outcome, and sink count. Show that an unknown Action, cycle, missing input, or invalid approval binding fails publication validation before work runs. This proof supplies the compiler contract for U3.

#### U2 · View the built-in Flow in Phoenix

- **Requirements and dependencies**. R1. None.
- **Surfaces and direction**. Add the local feature flag, Phoenix route, projection endpoint, and React asset entry. Project the built-in graph from `Jido.Flow.explain/1` into node and edge data for React Flow. Render inline Actions, wait conditions, and dependency types in the inspector.
- **Verification and completion**. Open the graph and inspect Prepare, Review, Deliver, and Output. Compare rendered edges with `Jido.Flow.explain/1`. Verify that disabled and non-local deployments do not serve the editor or its API.

#### U3 · Create, edit, and reopen a draft

- **Requirements and dependencies**. R2, R3. U1 supplies the graph contract. U2 supplies the page and canvas.
- **Surfaces and direction**. Add Ash Flow drafts and the editor create, duplicate, load, save, and validate actions. Add the work-order template, Action palette, typed handles, field editor, and inline diagnostics. Use one lock version for the draft and its saved layout.
- **Verification and completion**. In the browser, insert an evidence note step, bind it, save, reload, and inspect its values and position. Use a second tab to prove conflict handling. Attempt a type mismatch and a disconnected binding and check the node diagnostics.

#### U4 · Publish and select a revision

- **Requirements and dependencies**. R3, R5. U3 supplies a saved draft and validation.
- **Surfaces and direction**. Add immutable revisions, project binding, publication and selection actions, and their UI controls. Revalidate the exact draft under its lock version before publication. Record the Codec data and selected Action versions. Verify that the same canonical graph round-trips.
- **Verification and completion**. Publish revised graphs twice. Reopen both and compare the stored data. Reject malformed or stale publication and selection of a draft. Confirm that selecting an older published revision restores its reference for new orders.

#### U5 · Admit, run, and show a published Flow

- **Requirements and dependencies**. R4, R5. U4 supplies published versions and the project selection.
- **Surfaces and direction**. Extend `Hancho.Factory`, the RunJournal port, the Ash journal, and the Run resource for admission-time selection. Add a run link from the factory to the graph and status page. Keep review handling in the factory. Teach the runtime to surface errors when a referenced Action or revision is unavailable.
- **Verification and completion**. Start an order through Phoenix. Inspect its revision and wait. Activate another revision while the run waits, restart Hancho, and approve or reject via the existing review entry point. Prove that a crash after admission and before the first checkpoint reuses the persisted revision. Cover concurrent or duplicate start and approve paths. Check the legacy path and verify that a failed preflight leaves the Foreman slot usable.

#### U6 · Check the full operator path

- **Requirements and dependencies**. R1–R5. U5 supplies the integrated editor and runtime.
- **Surfaces and direction**. Add a deterministic browser test from creation through receipt, a restart scenario, and README setup instructions. Reuse the factory's test adapters and use fresh SQLite and Jido state. Keep the existing paid Codex test opt-in.
- **Verification and completion**. The browser test proves that the edited note reaches the review evidence and receipt, and that the reject path delivers no output. A separate runtime test proves resume after restart. The normal suite and an upgrade check on a copy of the old SQLite store pass.

### Work Graph

U1 and U2 can start in parallel. Both feed U3. The integration order then follows U3 → U4 → U5 → U6.

### Verification Contract

| Gate | Requirements and units | Pass condition |
|---|---|---|
| Flow contract | R2, R3, R5 · U1 | Explicit Catalog round-trip, inert validation, portable restart, and approval invariants pass. |
| Browser authoring | R1–R3 · U2–U4 | Graph matches Jido inspection. Draft edits persist. Bad graphs and stale saves are actionable. Publication is immutable. |
| Runtime and migration | R4, R5 · U5 | Existing runs retain legacy behavior. A pinned run resumes with its own revision. Duplicate approval produces one receipt. An upgraded copy can read old and new runs. |
| Browser to receipt | R1–R5 · U6 | A new Flow executes through Hancho and produces the expected evidence and receipt. Rejection makes zero calls to the outcome sink. |

Run the existing checks from the Hancho app. Use `mix ash.setup` on a fresh test state directory or a copy of the old data for migration verification.

```sh
mix format --check-formatted
mix compile --warnings-as-errors
mix ash_sqlite.generate_migrations --check
mix test
```

U2 adds a locked asset build. U6 adds a browser test command to the README. Confirm those commands against the new asset manifest during implementation.

### Rollout and Recovery

Apply additive Ash migrations first and start with the editor flag off. Enable it in local development and prove the deterministic sample path. To stop new authored runs, clear the project binding. Existing runs can still reach their pinned artifacts and use the normal review or resume path. Keep published resources and referenced Actions through that recovery. Halt activation if digest validation fails, a waiting run cannot reload, or a rejection invokes the outcome sink.

### Risks and Assumptions

- Jido's source supports data-defined Flows, codec round-trips, and durable execution. U1 proves their composition on Hancho's pinned version before the editor can publish. Resolve a compatibility failure there before U3.
- The existing review and journal support one wait. General-purpose waits or multiple review gates require a different factory contract.
- A definition is versioned data. Treat changes to a used Action or execution profile as versioned application changes so earlier revisions can still resolve.
- SQLite and the Foreman serve one local execution slot. This plan assumes the current single-operator demo.

### Open Planning Decisions

- **Deferred to the owner after U6**. A live Codex profile for authored Flows, broader editor distribution, and an import path for the legacy YAML. These decisions do not block the local release.

### Definition of Done

The operator can view, create, edit, validate, publish, select, and run a Flow through Hancho. A run links to its exact revision, resumes after restart, and delivers only after approval. The browser test proves an edited result moves through the factory. Migration and regression checks pass. The README records local setup and recovery.

### Planning Sources

- Pinned Jido guides for data authoring, inspection, and storage. [Runtime definitions](../../deps/jido/guides/flow-data/authoring-runtime-data.md) · [Inspection](../../deps/jido/guides/flow-data/flow-inspection.md) · [Storage](../../deps/jido/guides/flow-data/flow-storage.md)
- Jido's definition identity and security model informed the revision and Catalog boundaries. [Identity](../../deps/jido/guides/flow-data/flow-identity-and-versioning.md) · [Flow security](../../deps/jido/guides/flow-runtime/flow-security.md) · [Durable API](../../deps/jido/lib/jido/durable.ex)

## Adapter Results

- **Markdown**. This plan is the canonical document.
- **HTML and Beadwork**. Neither was requested.
