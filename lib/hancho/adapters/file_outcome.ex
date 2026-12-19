defmodule Hancho.Adapters.FileOutcome do
  @behaviour Hancho.Ports.OutcomeSink

  @impl true
  def record(run_id, outcome) do
    directory = Path.join(Application.fetch_env!(:hancho, :state_dir), "outcomes")
    name = run_id <> ".json"
    path = Path.join(directory, name)

    with :ok <- File.mkdir_p(directory),
         {:ok, contents} <- Jason.encode(outcome, pretty: true),
         :ok <- write_receipt(path, contents) do
      {:ok, "outcomes/" <> name}
    end
  end

  defp write_receipt(path, contents) do
    case File.read(path) do
      {:ok, ^contents} ->
        :ok

      {:ok, _} ->
        {:error, :delivery_receipt_conflict}

      {:error, :enoent} ->
        temporary = path <> ".pending"
        with :ok <- File.write(temporary, contents), do: File.rename(temporary, path)

      error ->
        error
    end
  end
end
