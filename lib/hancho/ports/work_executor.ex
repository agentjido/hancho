defmodule Hancho.Ports.WorkExecutor do
  @type evidence :: %{summary: String.t(), artifact: String.t()}

  @callback prepare(map(), String.t()) :: {:ok, evidence()} | {:error, term()}
end
