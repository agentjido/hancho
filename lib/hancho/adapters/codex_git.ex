defmodule Hancho.Adapters.CodexGit do
  @moduledoc "Prepares a tested commit in a local Realm checkout and delivers it after review."

  @behaviour Hancho.Ports.WorkExecutor
  @behaviour Hancho.Ports.OutcomeSink

  alias Hancho.Adapters.{FileOutcome, SampleExecutor}
  alias Jido.Harness
  alias Jido.Realm.Host

  @timeout 300_000
  @host_timeout 60_000

  @impl true
  def prepare(%{project: project} = order, run_id) when project != "demo",
    do: SampleExecutor.prepare(order, run_id)

  def prepare(%{kind: "software", source: "beadwork"} = order, run_id) do
    with {:ok, repository} <- repository(),
         {:ok, base} <- clean_head(repository),
         attempt = Base.encode16(:crypto.strong_rand_bytes(12), case: :lower),
         checkout = checkout_path(run_id, attempt),
         :ok <- File.mkdir_p(Path.dirname(checkout)),
         {:ok, _} <- git(repository, ["clone", "--no-local", "--", repository, checkout]),
         {:ok, _} <- git(checkout, ["remote", "remove", "origin"]),
         {:ok, _} <- git(checkout, ["checkout", "--detach", base]),
         {:ok, evidence} <- prepare_checkout(checkout, order, base) do
      {:ok, Map.merge(evidence, %{attempt: attempt, repository: repository})}
    end
  end

  def prepare(_order, _run_id), do: {:error, :coding_requires_local_beadwork_order}

  @impl true
  def record(run_id, %{order: %{project: project}} = outcome) when project != "demo",
    do: FileOutcome.record(run_id, outcome)

  def record(run_id, %{evidence: evidence} = outcome) do
    with {:ok, repository} <- repository(),
         true <- repository == evidence.repository,
         {:ok, head} <- clean_head(repository),
         :ok <- deliver(repository, checkout_path(run_id, evidence.attempt), head, evidence),
         {:ok, receipt} <- FileOutcome.record(run_id, outcome) do
      {:ok, receipt}
    else
      false -> {:error, :coding_repository_changed}
      error -> error
    end
  end

  defp prepare_checkout(checkout, order, base) do
    git = System.find_executable("git")
    mix = System.find_executable("mix")

    profile = %{
      provider: :local,
      checkout: checkout,
      policy: [:read, :write, :execute],
      tools: [git, mix],
      runner: :erlexec,
      limits: %{timeout_ms: @host_timeout, output_limit: 16_384}
    }

    with {:ok, realm} <- Host.open(profile: profile) do
      try do
        with {:ok, _} <- Host.read(realm, "mix.exs"),
             {:ok, harness_run_id} <- run_codex(checkout, order),
             {:ok, ^base} <- command(realm, [git, "rev-parse", "HEAD"]),
             {:ok, _} <- command(realm, [mix, "test"]),
             {:ok, _} <- command(realm, [git, "add", "-A"]),
             {:ok, _} <- command(realm, [git, "diff", "--cached", "--check"]),
             {:ok, stat} <- staged_changes(realm, git, harness_run_id),
             {:ok, _} <-
               command(realm, [
                 git,
                 "-c",
                 "user.name=Hancho",
                 "-c",
                 "user.email=hancho@localhost",
                 "-c",
                 "commit.gpgsign=false",
                 "-c",
                 "core.hooksPath=/dev/null",
                 "commit",
                 "-m",
                 "Hancho: #{order.title}",
                 "-m",
                 "Work order: #{order.id}"
               ]),
             {:ok, commit} <- command(realm, [git, "rev-parse", "HEAD"]) do
          {:ok,
           %{
             summary: "Codex changes passed mix test",
             artifact: "Commit #{commit}\n#{stat}",
             base: base,
             commit: commit,
             harness_run_id: harness_run_id
           }}
        else
          {:ok, _} -> {:error, :coding_changed_head}
          error -> error
        end
      after
        Host.close(realm)
      end
    end
  end

  defp staged_changes(realm, git, harness_run_id) do
    case command(realm, [git, "diff", "--cached", "--stat"]) do
      {:ok, ""} -> {:error, {:coding_produced_no_changes, harness_run_id}}
      result -> result
    end
  end

  defp run_codex(checkout, order) do
    prompt = """
    Implement this single Hancho work order in the current checkout.

    Title: #{order.title}

    Requirements:
    #{order.requirements}

    Acceptance:
    #{order.acceptance}

    Make the requested code and test changes here. Keep the change focused.
    Run mix test if useful. Leave your changes uncommitted for Hancho.
    """

    options = [
      cwd: checkout,
      sandbox_mode: :workspace_write,
      approval_mode: :auto_edit,
      runtime_timeout_ms: @timeout,
      await_timeout: @timeout + 15_000
    ]

    options =
      case System.get_env("HANCHO_CODEX_ACP_PATH") do
        nil -> options
        path -> Keyword.put(options, :acp_path, path)
      end

    case Harness.run(:codex, prompt, options) do
      {:ok, %Harness.RunResult{status: :completed, run_id: id}} ->
        {:ok, id}

      {:ok, %Harness.RunResult{status: status, error: error}} ->
        {:error, {:harness_run, status, error}}

      {:error, error} ->
        {:error, error}
    end
  end

  defp deliver(_repository, _checkout, commit, %{commit: commit}), do: :ok

  defp deliver(repository, checkout, base, %{base: base, commit: commit}) do
    with {:ok, ^base} <- git(checkout, ["rev-parse", "#{commit}^"]),
         {:ok, _} <-
           git(repository, [
             "fetch",
             "--no-tags",
             "--no-recurse-submodules",
             "--",
             checkout,
             commit
           ]),
         {:ok, _} <-
           git(repository, ["-c", "core.hooksPath=/dev/null", "merge", "--ff-only", commit]) do
      :ok
    else
      {:ok, _} -> {:error, :coding_candidate_changed}
      error -> error
    end
  end

  defp deliver(_repository, _checkout, _head, _evidence), do: {:error, :coding_base_changed}

  defp repository do
    case Application.get_env(:hancho, :coding_repository) do
      path when is_binary(path) ->
        path = Path.expand(path)

        if File.dir?(Path.join(path, ".git")) do
          {:ok, path}
        else
          {:error, :coding_repository_required}
        end

      nil ->
        {:error, :coding_repository_required}
    end
  end

  defp clean_head(repository) do
    with {:ok, ""} <- git(repository, ["status", "--porcelain"]),
         {:ok, head} <- git(repository, ["rev-parse", "HEAD"]) do
      {:ok, head}
    else
      {:ok, _} -> {:error, :coding_repository_dirty}
      error -> error
    end
  end

  defp checkout_path(run_id, attempt) do
    Path.join([Application.fetch_env!(:hancho, :state_dir), "checkouts", run_id, attempt])
  end

  defp git(cwd, args) do
    case System.cmd("git", args, cd: cwd, stderr_to_stdout: true) do
      {output, 0} ->
        {:ok, String.trim(output)}

      {output, code} ->
        {:error, {:git_failed, List.first(args), code, String.slice(output, 0, 1000)}}
    end
  end

  defp command(realm, argv) do
    case Host.run(realm, argv, timeout_ms: @host_timeout) do
      {:ok, %{exit_status: 0, output: output}} ->
        {:ok, String.trim(output)}

      {:ok, result} ->
        {:error, {:workspace_command_failed, Enum.at(argv, 1), result.exit_status, result.output}}

      {:error, _} = error ->
        error
    end
  end
end
