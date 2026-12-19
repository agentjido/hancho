defmodule Hancho.Ports.OutcomeSink do
  @doc "Record a result under a stable run ID. Repeated delivery must be safe."
  @callback record(String.t(), map()) :: {:ok, String.t()} | {:error, term()}
end
