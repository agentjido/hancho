defmodule Hancho.Ports.RunJournal do
  @moduledoc "Records work entering the factory and durable milestones reported by the runtime."

  alias Hancho.Factory.WorkOrder

  @callback list_orders(String.t()) :: {:ok, [WorkOrder.t()]} | {:error, term()}
  @callback snapshot(String.t()) :: {:ok, nil | map()} | {:error, term()}
  @callback workflow(String.t(), String.t()) :: {:ok, String.t() | nil} | {:error, term()}
  @callback admit(String.t(), map(), String.t() | nil) ::
              {:ok, %{order: map(), revision_id: String.t() | nil}} | {:error, term()}
  @callback observe(map()) :: :ok | {:error, term()}
end
