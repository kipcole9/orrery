defmodule Orrery.GitProjectTest do
  use ExUnit.Case, async: true

  # A directory holding one mix.exs with the given project keywords.
  defp mix_project(attributes, keywords) do
    dir = Path.join(System.tmp_dir!(), "orrery-project-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    File.write!(Path.join(dir, "mix.exs"), """
    defmodule Sample.MixProject do
      use Mix.Project

    #{attributes}

      def project do
        [
    #{keywords}
        ]
      end
    end
    """)

    dir
  end

  test "an app named by a literal atom" do
    dir = mix_project(~s(  @version "1.2.3"), "      app: :sample,\n      version: @version")
    assert Orrery.Git.project(dir) == %{kind: "elixir", app: "sample", version: "1.2.3"}
  end

  test "an app named by an attribute holding an atom" do
    dir =
      mix_project(
        ~s(  @version "0.1.0"\n  @app_name :image_lens_correction),
        "      app: @app_name,\n      version: @version"
      )

    assert %{app: "image_lens_correction", version: "0.1.0"} = Orrery.Git.project(dir)
  end

  test "an app named by String.to_atom/1 on an attribute holding a string" do
    dir =
      mix_project(
        ~s(  @version "1.0.0"\n  @app_name "image"),
        "      app: String.to_atom(@app_name),\n      version: @version"
      )

    assert %{app: "image", version: "1.0.0"} = Orrery.Git.project(dir)
  end

  test "another keyword ending in app is not taken for the app" do
    dir =
      mix_project(
        ~s(  @version "1.0.0"\n  @name :sample),
        "      otp_app: :other,\n      app: @name,\n      version: @version"
      )

    assert %{app: "sample"} = Orrery.Git.project(dir)
  end

  test "an app that cannot be read is nil, not a crash" do
    dir = mix_project(~s(  @version "1.0.0"), "      app: app_name(),\n      version: @version")
    assert %{kind: "elixir", app: nil, version: "1.0.0"} = Orrery.Git.project(dir)

    dir = mix_project(~s(  @version "1.0.0"), "      app: @missing,\n      version: @version")
    assert %{app: nil} = Orrery.Git.project(dir)
  end

  test "a directory with no build file has no project" do
    dir = Path.join(System.tmp_dir!(), "orrery-project-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    assert Orrery.Git.project(dir) == %{kind: nil, app: nil, version: nil}
  end
end
