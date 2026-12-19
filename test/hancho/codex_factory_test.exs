defmodule Hancho.CodexFactoryTest do
  use ExUnit.Case, async: false

  alias Hancho.Execution.Run
  alias Hancho.Factory

  @moduletag :live_codex
  @moduletag timeout: 1_200_000

  test "approves three Codex changes from Beadwork and delivers three tested Git commits" do
    root = System.fetch_env!("HANCHO_E2E_DIR") |> Path.expand()
    repo = Path.join(root, "repo")
    intake = Path.join(root, "intake")
    File.mkdir!(root)

    cmd!("mix", ["new", repo, "--app", "hancho_demo", "--module", "HanchoDemo"], root)
    baseline = init_repository(repo)
    File.mkdir!(intake)
    File.write!(Path.join(intake, "README.md"), "Hancho demo work orders\n")
    init_repository(intake)
    cmd!("bw", ["init", "--prefix", "factory"], intake)

    Application.put_env(:hancho, :coding_repository, repo)
    Application.put_env(:hancho, :beadwork_directory, intake)
    Application.put_env(:hancho, :enabled_work_sources, ["beadwork"])
    Application.put_env(:hancho, :work_executor, Hancho.Adapters.CodexGit)
    Application.put_env(:hancho, :outcome_sink, Hancho.Adapters.CodexGit)

    orders = [
      {"Normalize dispatch names",
       "Create HanchoDemo.Dispatch.normalize/1. Trim surrounding whitespace and lowercase the binary. Add ExUnit tests.",
       ~S|"dispatch" = HanchoDemo.Dispatch.normalize("  DiSpAtCh  ")|},
      {"Build dispatch keys",
       ~S|Add HanchoDemo.Dispatch.order_key/1. Prefix the normalized input with "work:". Reuse normalize/1. Add ExUnit tests.|,
       ~S|"work:sample" = HanchoDemo.Dispatch.order_key(" SAMPLE ")|},
      {"Classify dispatch priority",
       ~S|Add HanchoDemo.Dispatch.priority/1. Return :urgent for normalized "urgent" and :normal otherwise. Reuse normalize/1. Add ExUnit tests.|,
       ~S|:urgent = HanchoDemo.Dispatch.priority(" URGENT "); :normal = HanchoDemo.Dispatch.priority("standard")|}
    ]

    {head, commits, harness_runs} =
      Enum.reduce(orders, {baseline, [], []}, fn {title, requirements, check},
                                                 {parent, commits, harness_runs} ->
        bead_id =
          cmd!("bw", ["create", title, "--silent", "-d", requirements], intake)

        assert {:ok, work_orders} = Factory.list_orders("demo")
        order = Enum.find(work_orders, &String.ends_with?(&1.id, ":" <> bead_id))
        assert order && order.source == "beadwork"

        IO.puts("Starting #{title} (#{bead_id})")

        {:ok, %{id: run_id} = run} = Factory.start("demo", order.id)

        if run.state == :failed do
          {:ok, ref} = Jido.Durable.ref(Hancho.Jido, run_id)

          for harness_run <- Jido.Harness.Run.list(),
              {:ok, result} <- [Jido.Harness.Run.await(harness_run.run_id, 1_000)] do
            IO.puts("Codex result (#{result.status}): #{String.slice(result.text, 0, 600)}")
          end

          flunk("Work order failed: #{inspect(Jido.Durable.result(Hancho.Jido, ref), limit: 12)}")
        end

        assert %{state: :waiting, evidence: evidence} = run

        assert parent == evidence.base
        assert parent == cmd!("git", ["rev-parse", "HEAD"], repo)

        assert %{state: :waiting, work_order: %{source: "beadwork"}, review: %{decision: nil}} =
                 Ash.get!(Run, run_id, load: [:work_order, :review])

        assert {:ok, %{state: :completed, outcome: %{receipt: receipt}}} =
                 Factory.review("demo", order.id, "approve")

        assert evidence.commit == cmd!("git", ["rev-parse", "HEAD"], repo)
        assert parent == cmd!("git", ["rev-parse", "HEAD^"], repo)
        assert "" == cmd!("git", ["status", "--porcelain"], repo)

        assert %{state: :completed, review: %{decision: "approve"}, outcome: %{receipt: ^receipt}} =
                 Ash.get!(Run, run_id, load: [:review, :outcome])

        commit = evidence.commit
        harness_run = evidence.harness_run_id
        state_dir = Application.fetch_env!(:hancho, :state_dir)

        assert %{"evidence" => %{"commit" => ^commit, "harness_run_id" => ^harness_run}} =
                 state_dir |> Path.join(receipt) |> File.read!() |> Jason.decode!()

        assert {:ok, %{state: :completed}} = Factory.review("demo", order.id, "approve")
        assert commit == cmd!("git", ["rev-parse", "HEAD"], repo)
        cmd!("mix", ["run", "-e", check], repo)
        IO.puts("Approved #{bead_id} at #{commit} (Harness #{harness_run})")

        {commit, [commit | commits], [harness_run | harness_runs]}
      end)

    assert head == hd(commits)
    assert Enum.uniq(harness_runs) == harness_runs
    assert Enum.join(commits, "\n") == cmd!("git", ["rev-list", "#{baseline}..HEAD"], repo)
    assert cmd!("git", ["remote"], repo) == ""
    cmd!("mix", ["test"], repo)
    IO.puts("Verified repository #{repo}")
  end

  defp init_repository(path) do
    cmd!("git", ["init", "--initial-branch=main"], path)
    cmd!("git", ["config", "user.name", "Hancho Demo"], path)
    cmd!("git", ["config", "user.email", "hancho-demo@localhost"], path)
    cmd!("git", ["config", "commit.gpgsign", "false"], path)
    cmd!("git", ["add", "-A"], path)

    cmd!(
      "git",
      ["-c", "core.hooksPath=/dev/null", "commit", "-m", "Initialize Hancho demo"],
      path
    )

    cmd!("git", ["rev-parse", "HEAD"], path)
  end

  defp cmd!(command, arguments, path) do
    {output, code} = System.cmd(command, arguments, cd: path, stderr_to_stdout: true)
    assert code == 0, "#{command} failed in #{path}\n#{output}"
    String.trim(output)
  end
end
