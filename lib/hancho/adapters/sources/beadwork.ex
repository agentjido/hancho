defmodule Hancho.Adapters.Sources.Beadwork do
  @moduledoc "Reads ready work from an initialized Beadwork checkout."

  alias Hancho.Adapters.Sources.Issue
  alias Hancho.Projects.SourceLocation

  def list(project, location) do
    with {:ok, directory} <- SourceLocation.normalize("beadwork", location),
         true <- File.dir?(directory),
         {:ok, issues} <- ready(directory) do
      {:ok, for(issue <- issues, ready_issue?(issue), do: normalize(project, directory, issue))}
    else
      false -> {:error, :invalid_directory}
      error -> error
    end
  end

  def fetch(project, id, location) do
    with {:ok, issues} <- list(project, location) do
      case Enum.find(issues, &(&1.id == id)) do
        nil -> {:error, :not_found}
        issue -> {:ok, issue}
      end
    end
  end

  defp ready(directory) do
    case System.find_executable("bw") do
      nil ->
        {:error, :missing_executable}

      executable ->
        case System.cmd(executable, ["ready", "--json"], cd: directory, stderr_to_stdout: true) do
          {output, 0} ->
            case Jason.decode(output) do
              {:ok, issues} when is_list(issues) -> {:ok, issues}
              {:ok, nil} -> {:ok, []}
              _ -> {:error, :invalid_response}
            end

          {_, status} ->
            {:error, {:command_failed, status}}
        end
    end
  end

  defp ready_issue?(%{"id" => id, "type" => type, "status" => status}) do
    is_binary(id) and id != "" and is_binary(type) and type != "epic" and
      status in ["open", "in_progress"]
  end

  defp ready_issue?(_issue), do: false

  defp normalize(project, directory, issue) do
    namespace = :crypto.hash(:sha256, directory) |> Base.encode16(case: :lower)
    id = "beadwork:#{namespace}:#{issue["id"]}"

    Issue.order(project, "beadwork", id, %{
      title: issue["title"],
      body: issue["description"],
      revision: issue["updated_at"]
    })
  end
end
