defmodule Hancho.Ports.WorkSource do
  alias Hancho.Factory.WorkOrder

  @callback list(String.t()) ::
              {:ok, [WorkOrder.t()]}
              | {:partial, [WorkOrder.t()], [{String.t(), term()}]}
              | {:error, term()}
  @callback fetch(String.t(), String.t()) :: {:ok, WorkOrder.t()} | {:error, term()}
end
