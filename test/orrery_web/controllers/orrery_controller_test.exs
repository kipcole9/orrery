defmodule OrreryWeb.OrreryControllerTest do
  use OrreryWeb.ConnCase, async: false

  alias Orrery.Store

  # The application's store uses Orrery.StubCollector in the test
  # environment and does not collect at start, so the first test to need a
  # report asks for one.
  defp ensure_report do
    :ok = Store.subscribe()

    case Store.latest_json() do
      {:ok, _} ->
        :ok

      {:error, :not_ready} ->
        Store.refresh()
        assert_receive {:orrery, :refreshed, _}, 5_000
        :ok
    end
  end

  test "GET / renders the dashboard with the report inlined and a refresh button", %{conn: conn} do
    ensure_report()
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)

    assert body =~ ~s(<h1 id="title">Orrery</h1>)
    assert body =~ ~s(id="refresh")
    assert body =~ ~s(name="csrf-token")
    assert body =~ ~s(const DATA = {)
    assert body =~ ~s("root":"/stub")
    assert body =~ ~s(const STATUS = {)
  end

  test "GET /data.json returns the report", %{conn: conn} do
    ensure_report()
    conn = get(conn, ~p"/data.json")

    assert %{"root" => "/stub", "totals" => %{"groups" => 1}} = json_response(conn, 200)
  end

  test "GET /api/status reports the store's state", %{conn: conn} do
    ensure_report()
    conn = get(conn, ~p"/api/status")

    assert %{
             "ready" => true,
             "refreshing" => false,
             "generated_at" => generated,
             "schedule" => schedule
           } =
             json_response(conn, 200)

    assert is_binary(generated)
    assert schedule =~ "hourly"
  end

  test "POST /refresh starts a collection and answers 202", %{conn: conn} do
    ensure_report()
    conn = conn |> put_req_header("accept", "application/json") |> post(~p"/refresh")

    assert %{"result" => result, "status" => %{"ready" => true}} = json_response(conn, 202)
    assert result in ["started", "already_running"]
    assert_receive {:orrery, :refreshed, _}, 5_000
  end

  test "the waiting page shows the last error and polls for readiness" do
    status = %{ready: false, refreshing: true, last_error: "GitHub rejected the token"}

    body =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "waiting", "html", %{
        status: status
      })

    assert body =~ "Collecting the first report"
    assert body =~ "GitHub rejected the token"
    assert body =~ ~s(fetch("/api/status")

    body =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "waiting", "html", %{
        status: %{status | last_error: nil}
      })

    refute body =~ "The last collection failed"
  end

  test "the static rendering has no refresh button and no CSRF token" do
    json = Orrery.StubCollector.report() |> JSON.encode!() |> IO.iodata_to_binary()

    body =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "index", "html", %{
        data: json,
        status: %{ready: true, refreshing: false, next_refresh_at: nil, last_error: nil},
        mode: :static,
        csrf_token: nil
      })

    refute body =~ ~s(id="refresh")
    refute body =~ ~s(<meta name="csrf-token")
    assert body =~ ~s("root":"/stub")
  end

  # A `#` in a data URI starts its fragment, so an unescaped one cuts the SVG
  # off at the first colour and the browser shows no icon.
  test "the icon of both pages is a data URI with every hash escaped" do
    json =
      Orrery.StubCollector.report()
      |> JSON.encode!()
      |> IO.iodata_to_binary()

    index =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "index", "html", %{
        data: json,
        status: %{ready: true, refreshing: false, next_refresh_at: nil, last_error: nil},
        mode: :static,
        csrf_token: nil
      })

    waiting =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "waiting", "html", %{
        status: %{ready: false, refreshing: true, last_error: nil}
      })

    for body <- [index, waiting] do
      assert [_match, href] = Regex.run(~r/type="image\/svg\+xml"\s+href="([^"]+)"/, body)
      assert String.starts_with?(href, "data:image/svg+xml,")
      assert href =~ "fill=%22%23fab219%22"
      refute href =~ "#"
    end
  end

  # Safari before 26 cannot use an SVG icon, and a page that declares any icon
  # gets no /favicon.ico fallback, so the served pages name the ICO themselves.
  test "the served pages link favicon.ico and the standalone page does not", %{conn: conn} do
    ensure_report()
    ico_link = ~s(<link rel="icon" href="/favicon.ico?v=2" sizes="32x32")

    served = html_response(get(conn, ~p"/"), 200)
    assert served =~ ico_link

    waiting =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "waiting", "html", %{
        status: %{ready: false, refreshing: true, last_error: nil}
      })

    assert waiting =~ ico_link

    json =
      Orrery.StubCollector.report()
      |> JSON.encode!()
      |> IO.iodata_to_binary()

    standalone =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "index", "html", %{
        data: json,
        status: %{ready: true, refreshing: false, next_refresh_at: nil, last_error: nil},
        mode: :static,
        csrf_token: nil
      })

    refute standalone =~ "/favicon.ico"
  end

  test "GET /favicon.ico and /favicon.svg serve the icon", %{conn: conn} do
    icon = get(conn, "/favicon.ico")

    # An ICO file opens with a reserved word of zero and the type 1.
    assert <<0, 0, 1, 0, _rest::binary>> = response(icon, 200)

    svg = get(conn, "/favicon.svg")

    assert response(svg, 200) =~ "<svg"
    assert [content_type] = get_resp_header(svg, "content-type")
    assert content_type =~ "image/svg+xml"
  end

  test "report data is escaped so it cannot close the script element" do
    json = ~s|{"title":"</script><img src=x onerror=alert(1)>"}|

    body =
      Phoenix.Template.render_to_string(OrreryWeb.OrreryHTML, "index", "html", %{
        data: json,
        status: %{},
        mode: :static,
        csrf_token: nil
      })

    refute body =~ "</script><img"
    assert body =~ ~s(\\u003c/script\\u003e)
  end
end

defmodule OrreryWeb.OrreryControllerRepoRefreshTest do
  use OrreryWeb.ConnCase, async: false

  alias Orrery.Store

  test "POST /refresh with a repo collects that repository only", %{conn: conn} do
    :ok = Store.subscribe()
    if match?({:error, _}, Store.latest_json()), do: Store.refresh()

    if match?({:error, _}, Store.latest_json()),
      do: assert_receive({:orrery, :refreshed, _}, 5_000)

    conn =
      conn
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post(~p"/refresh", JSON.encode!(%{repo: "stub/one"}))

    assert %{"result" => result, "repo" => "stub/one"} = json_response(conn, 202)
    assert result in ["started", "already_running"]
    assert_receive {:orrery, :refreshed, _}, 5_000
    assert {:ok, %{"groups" => [%{"repos" => repos}]}} = Store.latest()
    assert Enum.any?(repos, &(&1["path"] == "stub/one"))
  end

  test "POST /releases refuses a repository the report does not have", %{conn: conn} do
    :ok = Store.subscribe()
    if match?({:error, _}, Store.latest_json()), do: Store.refresh()

    if match?({:error, _}, Store.latest_json()),
      do: assert_receive({:orrery, :refreshed, _}, 5_000)

    conn =
      conn
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post(~p"/releases", JSON.encode!(%{repo: "stub/nowhere"}))

    assert %{"error" => "no such repository in the report", "repo" => "stub/nowhere"} =
             json_response(conn, 422)

    conn =
      build_conn()
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post(~p"/releases", "{}")

    assert %{"error" => "repo is required"} = json_response(conn, 422)
  end

  test "an absurd repo value is refused before reaching the store", %{conn: conn} do
    conn =
      conn
      |> put_req_header("accept", "application/json")
      |> post(~p"/refresh", %{"repo" => String.duplicate("x", 500)})

    # Falls through to the plain refresh clause: no repo echoed back.
    assert %{"result" => _} = body = json_response(conn, 202)
    refute Map.has_key?(body, "repo")
  end
end
