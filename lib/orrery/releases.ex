defmodule Orrery.Releases do
  @moduledoc """
  Plans the GitHub releases a repository's tags are missing.

  A version tag (`v2.1.1`, `v1.0.0-rc.7`) pushed to origin with no GitHub
  release gets one: titled `"<Name> version <version>"`, as the releases
  made by hand were, with the tag's section of `CHANGELOG.md` as its notes.

  `section/2` finds a version's section in a changelog: from the `##`
  heading whose first version-like token is the version, to the next `##`
  heading. That one rule reads every heading shape the libraries use —
  `## [v2.1.1] — 2026-10-28`, `## [1.4.3] - 2026-10-01`, `## v0.3.0 (2026-07-01)`,
  `## [1.0.0-rc.7] — July 28th, 2026` and the rest.

  `notes/2` turns that section into the body of a release, as the releases
  made by hand were written: a heading that carries a date stays, one that
  only repeats the title goes, and the ex_cldr family's "This is the
  changelog for …" paragraph goes, so the body starts at its first `###`
  heading.

  `plan/3` decides which tags become releases, which of them are
  pre-releases, and which one, if any, is marked latest. Reading tags,
  releases and files, and creating releases, is `Orrery.Releases.Gh`'s.

  """

  @version ~r/\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?/
  @version_tag ~r/^v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?)$/

  # A heading carries a date when it names a year: 2026-10-28, (2026-07-01),
  # February 9th, 2026. A version's own numbers never run to four digits.
  @year ~r/\b(?:19|20)\d\d\b/

  # The paragraph every ex_cldr changelog section opens with, which repeats
  # the heading and points at the tags page.
  @boilerplate "This is the changelog for "

  @typedoc "A release to create for one tag."
  @type release :: %{
          tag: String.t(),
          version: String.t(),
          prerelease?: boolean(),
          latest?: boolean()
        }

  @doc """
  The section of a changelog for one version, heading included.

  ### Arguments

  * `changelog` is the text of a `CHANGELOG.md`.

  * `version` is a version without its `v`, such as `"2.1.1"`.

  ### Returns

  * `{:ok, section}`, the lines from the version's `##` heading to the
    next `##` heading, trailing blank lines removed, or

  * `{:error, :no_section}` when no `##` heading names the version.

  ### Examples

      iex> changelog = "# Changelog\\n\\n## [v2.1.1] — 2026-10-28\\n\\n### Fixed\\n\\n* A fix.\\n\\n## [v2.1.0] — 2026-10-27\\n"
      iex> Orrery.Releases.section(changelog, "2.1.1")
      {:ok, "## [v2.1.1] — 2026-10-28\\n\\n### Fixed\\n\\n* A fix."}

      iex> Orrery.Releases.section("## [Unreleased]\\n", "2.1.1")
      {:error, :no_section}

  """
  @spec section(String.t(), String.t()) :: {:ok, String.t()} | {:error, :no_section}
  def section(changelog, version) when is_binary(changelog) and is_binary(version) do
    lines = String.split(changelog, "\n")
    from_heading = Enum.drop_while(lines, &(not heading_for?(&1, version)))
    section_lines(from_heading)
  end

  defp section_lines([]) do
    {:error, :no_section}
  end

  defp section_lines([heading | rest]) do
    body = Enum.take_while(rest, &(not String.starts_with?(&1, "## ")))

    text =
      [heading | body]
      |> Enum.join("\n")
      |> String.trim_trailing()

    {:ok, text}
  end

  defp heading_for?("## " <> text, version) do
    match?([^version], Regex.run(@version, text))
  end

  defp heading_for?(_line, _version) do
    false
  end

  @doc """
  The release notes for one version: its changelog section, as a release
  body.

  The section's heading stays when it carries a date, as
  `## [v2.1.1] — 2026-10-28` does, and goes when it only repeats the
  release's title, as `## Cldr_Dates_Times v2.25.8` does. A paragraph
  beginning "This is the changelog for", with which every ex_cldr section
  opens, goes too.

  ### Arguments

  * `changelog` is the text of a `CHANGELOG.md`.

  * `version` is a version without its `v`, such as `"2.1.1"`.

  ### Returns

  * `{:ok, notes}`, the section with those lines removed and blank lines
    trimmed from both ends, or

  * `{:error, :no_section}` when no `##` heading names the version.

  ### Examples

      iex> changelog = "## [v2.1.1] — 2026-10-28\\n\\n### Fixed\\n\\n* A fix.\\n\\n## [v2.1.0] — 2026-10-27\\n"
      iex> Orrery.Releases.notes(changelog, "2.1.1")
      {:ok, "## [v2.1.1] — 2026-10-28\\n\\n### Fixed\\n\\n* A fix."}

      iex> changelog = "## Cldr Numbers v2.38.4\\n\\nThis is the changelog for Cldr v2.38.4 released on November 8th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-cldr/cldr_numbers/tags)\\n\\n### Bug Fixes\\n\\n* A fix.\\n"
      iex> Orrery.Releases.notes(changelog, "2.38.4")
      {:ok, "### Bug Fixes\\n\\n* A fix."}

      iex> Orrery.Releases.notes("## [Unreleased]\\n", "2.1.1")
      {:error, :no_section}

  """
  @spec notes(String.t(), String.t()) :: {:ok, String.t()} | {:error, :no_section}
  def notes(changelog, version) when is_binary(changelog) and is_binary(version) do
    with {:ok, section} <- section(changelog, version) do
      [heading | body] = String.split(section, "\n")

      notes =
        body
        |> without_boilerplate()
        |> with_heading(heading)
        |> Enum.join("\n")
        |> String.trim()

      {:ok, notes}
    end
  end

  defp with_heading(body, heading) do
    if Regex.match?(@year, heading) do
      [heading | body]
    else
      body
    end
  end

  # Drops the boilerplate paragraph: from a line that opens with it to the
  # blank line that ends it.
  defp without_boilerplate(lines) do
    case Enum.split_while(lines, &(not String.starts_with?(&1, @boilerplate))) do
      {_lines, []} -> lines
      {before, paragraph} -> before ++ Enum.drop_while(paragraph, &(String.trim(&1) != ""))
    end
  end

  @doc """
  The version a release tag names.

  ### Arguments

  * `tag` is a tag name.

  ### Returns

  * `{:ok, version}`, the `t:Version.t/0` of a tag written `v` and a
    semantic version, or

  * `:error` for any other tag.

  ### Examples

      iex> Orrery.Releases.version("v2.1.1")
      {:ok, Version.parse!("2.1.1")}

      iex> Orrery.Releases.version("cldr/48-0-0")
      :error

  """
  @spec version(String.t()) :: {:ok, Version.t()} | :error
  def version(tag) when is_binary(tag) do
    case Regex.run(@version_tag, tag) do
      [_tag, version] -> Version.parse(version)
      nil -> :error
    end
  end

  @doc """
  The title of a release, as the releases made by hand were titled.

  ### Arguments

  * `name` is the project's name, the `:name` in its `mix.exs`.

  * `version` is the version, without its `v`.

  ### Returns

  * The title.

  ### Examples

      iex> Orrery.Releases.title("Tempo", "2.1.1")
      "Tempo version 2.1.1"

  """
  @spec title(String.t(), String.t()) :: String.t()
  def title(name, version) when is_binary(name) and is_binary(version) do
    "#{name} version #{version}"
  end

  @doc """
  The releases to create for the tags that have none.

  A tag that is no version (`cldr/48-0-0`) is left alone. The rest are
  planned in version order. A pre-release is marked one, and only the
  highest stable version is marked latest, and only when it is among those
  being created, so a backfill never moves the latest release back.

  ### Arguments

  * `tags` is every tag on origin.

  * `released` is the tags that already have a GitHub release.

  ### Returns

  * A list of `t:release/0`, oldest version first.

  ### Examples

      iex> Orrery.Releases.plan(["v1.6.4", "v2.0.0", "v2.1.0", "v2.1.0-rc.1"], ["v1.6.4"])
      [
        %{tag: "v2.0.0", version: "2.0.0", prerelease?: false, latest?: false},
        %{tag: "v2.1.0-rc.1", version: "2.1.0-rc.1", prerelease?: true, latest?: false},
        %{tag: "v2.1.0", version: "2.1.0", prerelease?: false, latest?: true}
      ]

  """
  @spec plan([String.t()], [String.t()]) :: [release()]
  def plan(tags, released) when is_list(tags) and is_list(released) do
    released = MapSet.new(released)
    versions = Enum.flat_map(tags, &tagged_version/1)
    newest = newest_stable(versions)

    versions
    |> Enum.reject(fn {tag, _version} -> MapSet.member?(released, tag) end)
    |> Enum.sort_by(fn {_tag, version} -> version end, Version)
    |> Enum.map(fn {tag, version} ->
      %{
        tag: tag,
        version: to_string(version),
        prerelease?: match?([_ | _], version.pre),
        latest?: tag == newest
      }
    end)
  end

  @doc """
  The planned releases for the given versions.

  ### Arguments

  * `releases` is a list of planned releases, each with a `:version`, as
    `plan/2` or `Orrery.Releases.Gh.missing/1` return them.

  * `versions` is the versions wanted, without their `v`.

  ### Returns

  * The releases whose version is in `versions`, in their original order.

  ### Examples

      iex> planned = [%{tag: "v1.0.0", version: "1.0.0"}, %{tag: "v1.1.0", version: "1.1.0"}]
      iex> Orrery.Releases.for_versions(planned, ["1.1.0", "2.0.0"])
      [%{tag: "v1.1.0", version: "1.1.0"}]

  """
  @spec for_versions([map()], [String.t()]) :: [map()]
  def for_versions(releases, versions) when is_list(releases) and is_list(versions) do
    Enum.filter(releases, &(&1.version in versions))
  end

  defp tagged_version(tag) do
    case version(tag) do
      {:ok, version} -> [{tag, version}]
      :error -> []
    end
  end

  defp newest_stable(versions) do
    stable = Enum.filter(versions, fn {_tag, version} -> Enum.empty?(version.pre) end)

    case Enum.max_by(stable, fn {_tag, version} -> version end, Version, fn -> nil end) do
      {tag, _version} -> tag
      nil -> nil
    end
  end
end
