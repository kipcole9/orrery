defmodule Orrery.StoreReleasesTest do
  use ExUnit.Case, async: false

  alias Orrery.ScriptedCollector
  alias Orrery.Store
  alias Orrery.StubCollector

  setup do
    data_dir =
      Path.join(System.tmp_dir!(), "dashboard-releases-#{System.unique_integer([:positive])}")

    File.mkdir_p!(data_dir)
    on_exit(fn -> File.rm_rf(data_dir) end)
    :ok = Store.subscribe()
    %{data_dir: data_dir}
  end

  # A report whose one repository is missing the GitHub releases for its two
  # newest hex versions.
  defp report do
    repo = %{StubCollector.repo("stub/one") | missing_releases: ["1.2.0", "1.1.0"]}
    base = StubCollector.report()
    [group] = base.groups
    %{base | groups: [%{group | repos: [repo]}], totals: %{base.totals | repos: 1}}
  end

  defp start_store(data_dir, releaser) do
    name = :"store_#{System.unique_integer([:positive])}"
    report = report()

    start_supervised!(
      {Store,
       name: name,
       data_dir: data_dir,
       collector: ScriptedCollector,
       collector_options: [reply: fn -> {:ok, report} end, test_pid: self()],
       releaser: releaser,
       refresh_interval: :timer.hours(24)}
    )

    assert_receive {:orrery, :refreshed, _}
    name
  end

  test "creates the missing releases, then collects the repository again", %{
    data_dir: data_dir
  } do
    store = start_store(data_dir, Orrery.StubReleaser)

    assert Store.create_releases(store, "stub/one") == :started
    assert_receive {:collecting_one, "stub/one", _pid}

    assert_receive {:orrery, :refreshed,
                    %{
                      refreshing: false,
                      releasing_repo: nil,
                      last_releases: %{
                        repo: "stub/one",
                        created: ["v1.2.0", "v1.1.0"],
                        failed: [],
                        untagged: [],
                        error: nil
                      }
                    }}
  end

  test "a releaser that fails is reported in the status, and the repository is still collected",
       %{data_dir: data_dir} do
    store = start_store(data_dir, Orrery.FailingReleaser)

    assert Store.create_releases(store, "stub/one") == :started
    assert_receive {:collecting_one, "stub/one", _pid}

    assert_receive {:orrery, :refreshed,
                    %{last_releases: %{repo: "stub/one", created: [], error: "gh: not logged in"}}}
  end

  test "a repository the report does not have, or one missing nothing, is refused", %{
    data_dir: data_dir
  } do
    store = start_store(data_dir, Orrery.StubReleaser)

    assert Store.create_releases(store, "stub/nowhere") == {:error, :unknown_repo}

    # After a refresh the stub collector answers with no missing releases.
    assert Store.refresh_repo(store, "stub/one") == :started
    assert_receive {:orrery, :refreshed, _}
    assert Store.create_releases(store, "stub/one") == {:error, :nothing_missing}
  end
end
