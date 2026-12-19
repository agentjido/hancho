defmodule Hancho.Adapters.Sources.Linear do
  @moduledoc "Reads open issues in one Linear team through Jido Connect."

  alias Hancho.Adapters.Sources.Issue
  alias Hancho.Projects.SourceLocation
  alias Jido.Connect.Linear.Client.{Response, Transport}

  @fields "id title description url updatedAt team { id } state { type }"
  @list_query """
  query HanchoIssues($filter: IssueFilter) {
    issues(filter: $filter, first: 100, orderBy: updatedAt) {
      nodes { #{@fields} }
    }
  }
  """
  @get_query "query HanchoIssue($id: String!) { issue(id: $id) { #{@fields} } }"
  @closed ["completed", "canceled", "duplicate"]

  def list(project, location) do
    with {:ok, team} <- SourceLocation.normalize("linear", location),
         filter = %{team: %{id: %{eq: team}}, state: %{type: %{nin: @closed}}},
         {:ok, data} <- query(@list_query, %{filter: filter}) do
      case data do
        %{"issues" => %{"nodes" => issues}} when is_list(issues) ->
          {:ok,
           for(issue <- issues, open_issue?(issue, team), do: normalize(project, team, issue))}

        _ ->
          {:error, :invalid_response}
      end
    end
  end

  def fetch(project, id, location) do
    with {:ok, team} <- SourceLocation.normalize("linear", location),
         {:ok, issue_id} <- issue_id(team, id),
         {:ok, data} <- query(@get_query, %{id: issue_id}),
         issue = data["issue"],
         true <- open_issue?(issue, team) and issue["id"] == issue_id do
      {:ok, normalize(project, team, issue)}
    else
      false -> {:error, :not_found}
      error -> error
    end
  end

  defp issue_id(team, id) do
    case String.split(id, ":") do
      ["linear", ^team, issue] ->
        if SourceLocation.uuid?(issue), do: {:ok, issue}, else: {:error, :not_found}

      _ ->
        {:error, :not_found}
    end
  end

  defp open_issue?(%{"id" => id, "team" => %{"id" => team}, "state" => %{"type" => state}}, team)
       when is_binary(state), do: SourceLocation.uuid?(id) and state not in @closed

  defp open_issue?(_issue, _team), do: false

  defp normalize(project, team, issue) do
    Issue.order(project, "linear", "linear:#{team}:#{issue["id"]}", %{
      title: issue["title"],
      body: issue["description"],
      url: issue_url(issue["url"]),
      revision: issue["updatedAt"]
    })
  end

  defp issue_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: "linear.app", userinfo: nil} -> url
      _ -> nil
    end
  end

  defp issue_url(_url), do: nil

  defp query(document, variables) do
    case System.get_env("HANCHO_LINEAR_API_KEY") || System.get_env("LINEAR_API_KEY") do
      nil ->
        {:error, :missing_credentials}

      key ->
        {:api_key, key}
        |> Transport.request()
        |> Transport.graphql(document, variables)
        |> Response.handle_graphql_response()
        |> case do
          {:ok, data} -> {:ok, data}
          {:error, %{status: 404}} -> {:error, :not_found}
          {:error, _} -> {:error, :provider_unavailable}
        end
    end
  end
end
