defmodule Hancho.Factory.WorkOrder do
  @moduledoc "The result a project requests and the evidence required for acceptance."

  @enforce_keys [:id, :project, :kind, :title, :requirements, :acceptance, :source_revision]
  defstruct @enforce_keys ++ [:source, :source_url]

  @type t :: %__MODULE__{
          id: String.t(),
          project: String.t(),
          kind: String.t(),
          title: String.t(),
          requirements: String.t(),
          acceptance: String.t(),
          source_revision: String.t(),
          source: String.t() | nil,
          source_url: String.t() | nil
        }

  def run_id(project, id) do
    :crypto.hash(:sha256, :erlang.term_to_binary({project, id}))
    |> Base.encode16(case: :lower)
  end
end
