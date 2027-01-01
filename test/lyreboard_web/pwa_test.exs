defmodule LyreboardWeb.PwaTest do
  @moduledoc "The pieces Android needs to offer 'Install app'."
  use LyreboardWeb.ConnCase, async: true

  test "pages link the manifest and theme colour", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    assert html =~ ~s(rel="manifest")
    # a stable address (not digested): Android identifies an installed app by it
    assert html =~ ~s(<link rel="manifest" href="/manifest.webmanifest">)
    assert html =~ ~s(name="theme-color")
  end

  test "the manifest is installable: standalone, start_url, 192 and 512 icons", %{conn: conn} do
    manifest = conn |> get("/manifest.webmanifest") |> response(200) |> Jason.decode!()

    assert manifest["display"] == "standalone"
    assert manifest["start_url"] == "/"
    sizes = Enum.map(manifest["icons"], & &1["sizes"])
    assert "192x192" in sizes and "512x512" in sizes

    for %{"src" => src} <- manifest["icons"] do
      assert build_conn() |> get(src) |> response(200), "#{src} should be served"
    end
  end

  test "the service worker and offline page are served from the root", %{conn: conn} do
    assert conn |> get("/sw.js") |> response(200) =~ "addEventListener"
    assert build_conn() |> get("/offline.html") |> response(200) =~ "offline"
  end
end
