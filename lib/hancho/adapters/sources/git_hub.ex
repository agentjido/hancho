defmodule Hancho.Adapters.Sources.GitHub do
  @moduledoc "Reads open issues in one GitHub repository through Jido Connect."

  alias Hancho.Adapters.Sources.Issue
  alias Hancho.Projects.SourceLocation
  alias Jido.Connect.GitHub.Client.Transport

  def list(project, location) do
    with {:ok, repo} <- SourceLocation.normalize("github", location),
         {:ok, issues} <- get("/repos/#{repo}/issues", state: "open", per_page: 100) do
      if is_list(issues) do
        {:ok, for(issue <- issues, open_issue?(issue), do: normalize(project, repo, issue))}
      else
        {:error, :invalid_response}
      end
    end
  end

  def fetch(project, id, location) do
    with {:ok, repo} <- SourceLocation.normalize("github", location),
         {:ok, number} <- issue_number(repo, id),
         {:ok, issue} <- get("/repos/#{repo}/issues/#{number}"),
         true <- open_issue?(issue) and issue["number"] == number do
      {:ok, normalize(project, repo, issue)}
    else
      false -> {:error, :not_found}
      error -> error
    end
  end

  defp issue_number(repo, id) do
    case String.split(id, ":") do
      ["github", owner, name, number] ->
        with true <- "#{owner}/#{name}" == repo,
             {number, ""} when number > 0 <- Integer.parse(number),
             true <- id == external_id(repo, number) do
          {:ok, number}
        else
          _ -> {:error, :not_found}
        end

      _ ->
        {:error, :not_found}
    end
  end

  defp external_id(repo, number), do: "github:#{String.replace(repo, "/", ":")}:#{number}"

  defp open_issue?(%{"state" => "open", "number" => n} = issue) when is_integer(n) and n > 0,
    do: not Map.has_key?(issue, "pull_request")

  defp open_issue?(_issue), do: false

  defp normalize(project, repo, issue) do
    number = issue["number"]

    Issue.order(project, "github", external_id(repo, number), %{
      title: issue["title"],
      body: issue["body"],
      revision: issue["updated_at"],
      url: "https://github.com/#{repo}/issues/#{number}"
    })
  end

  defp get(path, params \\ []) do
    token =
      System.get_env("HANCHO_GITHUB_TOKEN") || System.get_env("GH_TOKEN") ||
        System.get_env("GITHUB_TOKEN")

    request = Transport.request(token || "")
    request = if token, do: request, else: Req.Request.delete_header(request, "authorization")

    case Req.get(request, url: path, params: params) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: 404}} -> {:error, :not_found}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, _} -> {:error, :provider_unavailable}
    end
  end
end
