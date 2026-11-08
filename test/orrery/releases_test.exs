defmodule Orrery.ReleasesTest do
  use ExUnit.Case, async: true

  alias Orrery.Releases

  doctest Orrery.Releases

  describe "section/2 reads every heading shape the libraries use" do
    # One heading of each shape found across the Tempo and Localize
    # families on 2026-10-28, each followed by another release.
    @shapes [
      {"tempo", "## [v2.1.1] — 2026-10-28", "2.1.1"},
      {"calendrical", "## [2.2.0] — 2026-10-27", "2.2.0"},
      {"intl", "## [0.4.0] - 2026-09-30", "0.4.0"},
      {"localize", "## [1.4.3] — October 12th, 2026", "1.4.3"},
      {"ical", "## v3.2.0", "3.2.0"},
      {"localize_erl", "## 0.1.0", "0.1.0"},
      {"localize_lua", "## 0.1.0 — 2026-09-30", "0.1.0"},
      {"unity", "## v0.6.0 (2026-09-10)", "0.6.0"},
      {"date-holidays", "## [1.4.14](https://example.com/compare/1.4.13...1.4.14) (2025-01-02)",
       "1.4.14"},
      {"pre-release", "## [1.0.0-rc.7] — July 28th, 2026", "1.0.0-rc.7"}
    ]

    for {name, heading, version} <- @shapes do
      @heading heading
      @version version

      test "#{name}: #{heading}" do
        changelog =
          "# Changelog\n\n#{@heading}\n\n### Fixed\n\n* One.\n\n## [v0.0.1] — 2020-01-01\n\n* Old.\n"

        assert Releases.section(changelog, @version) ==
                 {:ok, "#{@heading}\n\n### Fixed\n\n* One."}
      end
    end
  end

  describe "section/2" do
    test "the last section runs to the end of the file" do
      changelog = "## [v1.1.0] — 2026-02-01\n\n* New.\n\n## [v1.0.0] — 2026-01-01\n\n* First.\n\n"
      assert Releases.section(changelog, "1.0.0") == {:ok, "## [v1.0.0] — 2026-01-01\n\n* First."}
    end

    test "a version named only in another section's body is no heading" do
      changelog = "## [v1.1.0] — 2026-02-01\n\n* Fixes what 1.0.0 got wrong.\n"
      assert Releases.section(changelog, "1.0.0") == {:error, :no_section}
    end

    test "a pre-release is not its release" do
      changelog = "## [1.0.0-rc.1] — 2026-01-01\n\n* Candidate.\n"
      assert Releases.section(changelog, "1.0.0") == {:error, :no_section}
    end

    test "a version is not a prefix of a longer one" do
      changelog = "## [v1.0.10] — 2026-01-01\n\n* Ten.\n"
      assert Releases.section(changelog, "1.0.1") == {:error, :no_section}
    end
  end

  describe "notes/2" do
    # The section shapes the ex_cldr family writes, read 2026-11-08.
    test "a dateless cldr heading and its boilerplate paragraph go" do
      changelog =
        "# Changelog\n\n## Cldr_Dates_Times v2.25.8\n\n" <>
          "This is the changelog for Cldr_Dates_Times v2.25.8 released on November 7th, 2026.  " <>
          "For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-cldr/cldr_dates_times/tags)\n\n" <>
          "### Bug Fixes\n\n* Fix a `BadMapError`.\n\n## Cldr_Dates_Times v2.25.7\n"

      assert Releases.notes(changelog, "2.25.8") ==
               {:ok, "### Bug Fixes\n\n* Fix a `BadMapError`."}
    end

    test "a double-spaced heading with the word version goes too" do
      changelog =
        "##  Cldr Units SQL v1.0.1\n\nThis is the changelog for Cldr Units SQL v1.0.1 released on August 28th, 2023.\n\n### Bug Fixes\n\n* One.\n"

      assert Releases.notes(changelog, "1.0.1") == {:ok, "### Bug Fixes\n\n* One."}

      changelog = "## Cldr Utils version 2.29.7\n\n### Bug Fixes\n\n* One.\n"
      assert Releases.notes(changelog, "2.29.7") == {:ok, "### Bug Fixes\n\n* One."}
    end

    test "a heading that carries a date stays, in every shape" do
      for heading <- [
            "## [v2.1.1] — 2026-10-28",
            "## v0.6.0 (2026-09-10)",
            "## [1.4.3] — October 12th, 2026",
            "## Cldr Territories v2.12.0 February 9th, 2026"
          ] do
        [version] = Regex.run(~r/\d+\.\d+\.\d+/, heading)
        changelog = "#{heading}\n\n### Fixed\n\n* One.\n"
        assert Releases.notes(changelog, version) == {:ok, "#{heading}\n\n### Fixed\n\n* One."}
      end
    end

    test "a boilerplate paragraph wrapped over two lines goes whole" do
      changelog =
        "## Cldr v1.0.0\n\nThis is the changelog for Cldr v1.0.0 released on May 1st, 2020.\nFor older changelogs please consult the release tag on GitHub\n\n### Enhancements\n\n* One.\n"

      assert Releases.notes(changelog, "1.0.0") == {:ok, "### Enhancements\n\n* One."}
    end

    test "a section with nothing but a heading and boilerplate is empty notes" do
      changelog =
        "## Cldr v1.0.0\n\nThis is the changelog for Cldr v1.0.0 released on May 1st, 2020.\n"

      assert Releases.notes(changelog, "1.0.0") == {:ok, ""}
    end
  end

  describe "plan/2" do
    test "a backfill under a newer release marks none latest" do
      assert [%{tag: "v1.0.0", latest?: false}] = Releases.plan(["v1.0.0", "v2.0.0"], ["v2.0.0"])
    end

    test "a tag that names no version is left alone" do
      assert Releases.plan(["cldr/48-0-0", "release-77-1", "main"], []) == []
    end

    test "nothing is planned when every tag has its release" do
      assert Releases.plan(["v1.0.0", "v1.1.0"], ["v1.0.0", "v1.1.0"]) == []
    end

    test "a pre-release is never marked latest, even alone" do
      assert [%{prerelease?: true, latest?: false}] = Releases.plan(["v1.0.0-rc.1"], [])
    end
  end
end
