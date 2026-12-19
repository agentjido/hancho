defmodule Hancho.Flows.EditorActions do
  @moduledoc false

  alias Jido.Joi

  def input_schema, do: Joi.object(%{order: Joi.map(), run_id: Joi.string()})

  def output_schema do
    Joi.object(%{
      decision: Joi.string(),
      evidence: Joi.map(),
      receipt: Joi.string() |> Joi.optional()
    })
  end

  defmodule Prepare do
    use Jido.Action,
      name: "prepare_sample_evidence",
      id: "hancho/prepare-sample",
      vsn: 1,
      schema: Joi.object(%{order: Joi.map(), run_id: Joi.string()}),
      output_schema: Joi.object(%{summary: Joi.string(), artifact: Joi.string()})

    @impl true
    def run(%{order: order, run_id: id}, _context) do
      Hancho.Adapters.SampleExecutor.prepare(order, id)
    end
  end

  defmodule Note do
    use Jido.Action,
      name: "add_evidence_note",
      id: "hancho/evidence-note",
      vsn: 1,
      schema: Joi.object(%{evidence: Joi.map(), note: Joi.string()}),
      output_schema: Joi.object(%{summary: Joi.string(), artifact: Joi.string()})

    @impl true
    def run(%{evidence: %{summary: summary, artifact: artifact}, note: note}, _context) do
      {:ok, %{summary: summary, artifact: artifact <> "\n\n" <> note}}
    end
  end

  defmodule Deliver do
    use Jido.Action,
      name: "deliver_reviewed_sample",
      id: "hancho/deliver-sample",
      vsn: 1,
      schema:
        Joi.object(%{
          order: Joi.map(),
          run_id: Joi.string(),
          evidence: Joi.map(),
          decision: Joi.enum(["approve", "reject"])
        }),
      output_schema:
        Joi.object(%{
          decision: Joi.string(),
          evidence: Joi.map(),
          receipt: Joi.string() |> Joi.optional()
        })

    @impl true
    def run(%{decision: "approve", order: order, run_id: id, evidence: evidence}, _context) do
      with {:ok, receipt} <-
             Hancho.Adapters.FileOutcome.record(id, %{order: order, evidence: evidence}) do
        {:ok, %{decision: "approve", evidence: evidence, receipt: receipt}}
      end
    end

    def run(%{decision: "reject", evidence: evidence}, _context) do
      {:ok, %{decision: "reject", evidence: evidence}}
    end
  end
end
