# Hancho v2

Hancho is a Phoenix factory spike. It runs software and research sample work
through a shared workflow. It shows how a project can use the same execution
and review process with different input and output adapters.

## Run the demo

Use Elixir 1.19 or later.

```sh
mix setup
mix phx.server
```

Mix fetches Jidoka UI from GitHub at the revision pinned in `mix.exs`.

Open the [Demo project board](http://localhost:4000/projects/demo). Start a work
order in **Ready**, then open **Review evidence** on the card to approve or
reject it. The factory puts the card in **Done** after it records the decision.
Approval saves a JSON result under
`.hancho/outcomes/`. After the run ends, the Foreman can admit the next order.
Set `HANCHO_STATE_DIR` to use another directory. Use a fresh directory to
repeat the demo from the start. If you already installed the spike, run
`mix ash.setup` to create or migrate the database before starting Phoenix.

```sh
mix test
mix format --check-formatted
mix compile --warnings-as-errors
```

## Create a project

Open **New project** in the board sidebar. Enter a name and a project key.
Select **Sample work**, enter source locations, or leave the sources empty.
Each project has its own Kanban board. Use **Settings** to change its sources
and see its default flow. The board keeps work orders that Hancho has already
admitted, even if you remove their source.

Use the project's **Flow Editor** to publish a revision and set it as the
default. New work orders start with the built-in flow until you select a
published revision. The editor flag controls access to the editor. New runs
use the saved default even when the editor is off.

## Edit and run a flow

From the Hancho application directory, build the React Flow assets. Start
Phoenix with a new state directory for the sample work orders.

```sh
npm --prefix assets ci
npm --prefix assets run check
npm --prefix assets run build
export HANCHO_STATE_DIR="$(mktemp -d)"
export HANCHO_FLOW_EDITOR=1 HANCHO_WORK_SOURCES=sample
mix ash.setup
mix phx.server
```

Open [Flow Editor](http://127.0.0.1:4000/flows). Create a draft, add an evidence
note, and set its evidence input to **Prepare evidence**. Set the evidence
input of **Review** to the new note. Save, validate, and publish the draft.
Set the revision as the project default. Return to Hancho, start the release
work order, and open **View flow run**. After approval, **Open receipt** shows
the evidence that the reviewer approved.

The editor is available on loopback in development and test. Authored flows
use sample execution and local JSON receipts. A run retains its published
revision when the project default changes. To use the built-in flow for new
orders, select **Use built-in default** in the editor.

Run the browser test against the fresh sample server. Use a new state
directory for each test run.

```sh
cd assets
npx playwright install chromium
npm run test:e2e
```

Set `HANCHO_E2E_URL` to use a different local server URL.

## Factory roles

| Role | Spike implementation |
|---|---|
| Hancho | A Jido Agent checks the project catalog. |
| Program | An optional layer for rules that apply across several projects. |
| Project | A Jido Agent loads a work order from the configured source and checks its work kind. |
| Foreman | A Jido Agent reserves one execution slot. A run that waits for review keeps that slot. |
| Work order | A Hancho record with a stable ID, work kind, requirements, acceptance criteria, and source revision. |
| Run | A durable Jido Flow prepares evidence, waits for a decision, and records an approved outcome. |
| Attempt | An execution record to add when the workflow supports step retry policy. |

Each project has a Jido Project Agent and a Foreman. Each work order has one
durable run in this spike. The Foreman saves its run ID before the Flow starts.
If Hancho stops before the first Flow checkpoint, start the same work order
again. If the Flow already waits for a decision, reopen the page to continue.
The Foreman can release a completed run even if the process stopped before the
original release.

## Ports and adapters

Phoenix is the inbound adapter. Its controller calls `Hancho.Factory`. The
core uses Hancho work-order and evidence data. Outbound adapters implement
behaviours in `Hancho.Ports`.

| Port | Adapter in the spike |
|---|---|
| `WorkSource` | Sample orders, GitHub Issues, Linear, and Beadwork |
| `WorkExecutor` | Deterministic software and research evidence |
| `OutcomeSink` | Local JSON files keyed by run ID |
| `RunJournal` | Ash Domains and Resources backed by SQLite |

The current spike uses one local BEAM instance and an unauthenticated
development UI. Use it on a trusted machine when you connect a private source.
The default executor produces sample evidence. Source access is read-only.
The optional global Codex repository applies to the Demo project's built-in flow.

## Work sources

Set source locations in **Project settings**. Each project can use one
GitHub repository, one Linear team, one Beadwork checkout, and sample work.
Credentials come from the Hancho process environment.

The Demo project uses `HANCHO_WORK_SOURCES` until you save its settings.
The default is `sample`. The location variables below apply to this Demo
configuration.

| Source | Configuration | Work Hancho reads |
|---|---|---|
| `github` | `HANCHO_GITHUB_REPO=owner/repo`. For authenticated access, set `HANCHO_GITHUB_TOKEN`, `GH_TOKEN`, or `GITHUB_TOKEN` with issue read access. | The first 100 open items returned by the repository Issues endpoint. Hancho skips pull requests. |
| `linear` | `HANCHO_LINEAR_TEAM_ID` with the team UUID. Set `HANCHO_LINEAR_API_KEY` or `LINEAR_API_KEY` with read access to the team. | Up to 100 open issues, ordered by most recent update. |
| `beadwork` | `HANCHO_BEADWORK_DIRECTORY` with the path to an initialized [Beadwork](https://github.com/jallum/beadwork) checkout. Put `bw` on `PATH`. | Ready tasks from `bw ready --json`. Hancho skips epics. |

```sh
HANCHO_WORK_SOURCES=github,beadwork \
  HANCHO_GITHUB_REPO=owner/repo \
  HANCHO_BEADWORK_DIRECTORY=/path/to/checkout \
  mix phx.server
```

GitHub and Linear use [Jido Connect](https://github.com/agentjido/jido_connect).
Hancho maps source titles and descriptions to work orders. If the issue
description contains an Acceptance or Acceptance Criteria heading, Hancho uses
that section. When the Foreman admits an order, Ash stores its ID, source,
revision, link when available, and work requirements. Saved orders stay
available for review if the source goes offline or closes the issue.

## Run the live Codex test

Install Git and Beadwork, sign in to Codex, and install the Codex ACP adapter
`@agentclientprotocol/codex-acp@2.10.0`.
Check the adapter with `mix jido_harness.check --providers codex --strict`.
Set `HANCHO_CODEX_ACP_PATH` to use a specific adapter executable.

From the Hancho application directory, use a fresh path for both the demo
and its state. The live test creates a Mix repository and a separate Beadwork
intake repository. It sends three prompts to Codex and approves the three
results through Hancho. This uses your Codex session.

```sh
HANCHO_E2E_DIR="$PWD/../hancho-codex-demo" \
  HANCHO_STATE_DIR="$PWD/.hancho/codex-demo-state" \
  mix test --only live_codex test/hancho/codex_factory_test.exs
```

For manual use in development, set `HANCHO_CODING_REPOSITORY` to a clean
local Mix repository. Enable the `beadwork` source and set
`HANCHO_BEADWORK_DIRECTORY` to a trusted intake checkout. The app uses
Jido Harness with Codex workspace-write mode. Jido Realm opens each local
checkout and runs the Git and test commands. The local Realm runner uses
the host user's access, so use trusted work orders and repositories.

Hancho keeps the candidate commit in a separate checkout until approval.
Approval checks that the target still has the expected parent, fast-forwards
it, and saves the commit and Harness run ID in the outcome receipt. Rejection
leaves the target unchanged. Candidate checkouts stay under
`HANCHO_STATE_DIR/checkouts` for inspection.

## Factory records

Ash stores business records in `.hancho/factory.sqlite3`.

| Domain | Resource | When Hancho writes it |
|---|---|---|
| `Hancho.Projects` | `Project` | When you create or rename a project. |
| `Hancho.Projects` | `Source` | When you save the providers and locations for a project. |
| `Hancho.Work` | `WorkOrder` | At admission. Saves the source ID and revision, requirements, and acceptance criteria. A start retry reuses the saved snapshot. |
| `Hancho.Execution` | `Run` | At admission and when the runtime reports a review wait, completion, or failure. |
| `Hancho.Execution` | `Review` | When evidence is ready for review and when a decision has been accepted. |
| `Hancho.Execution` | `Outcome` | After approved delivery. Stores the receipt for the output adapter. |
| `Hancho.Flows` | `Draft` | On draft creation and save. Stores the graph, layout, and lock version. |
| `Hancho.Flows` | `Revision` | On publication. Stores the immutable graph and the Jido Codec definition. |
| `Hancho.Flows` | `ProjectBinding` | When the operator selects the default for new work orders. |

Jido stores execution checkpoints and Foreman state under `.hancho/jido/`.
Hancho uses those checkpoints to recover work. It can record a completed run
again without creating duplicate review or outcome records. Active runs
created before Ash was installed can still complete through Jido. Hancho does
not reconstruct their original work-order snapshots.

Run `iex -S mix` after setup to inspect the records and their relationships.

```elixir
Ash.read!(Hancho.Execution.Run, load: [:work_order, :review, :outcome])
```
