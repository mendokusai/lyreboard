defmodule LyreboardWeb.SocialCardTest do
  use LyreboardWeb.ConnCase, async: true

  test "the welcome page carries link-preview tags with an absolute card image", %{conn: conn} do
    html = conn |> get(~p"/welcome") |> html_response(200)
    doc = LazyHTML.from_document(html)

    image = doc |> LazyHTML.query(~s(meta[property="og:image"])) |> LazyHTML.attribute("content")
    assert [url] = image
    assert url =~ ~r{^https?://[^/]+/icons/social-card}

    assert [_] =
             doc |> LazyHTML.query(~s(meta[property="og:title"])) |> LazyHTML.attribute("content")

    assert ["summary_large_image"] =
             doc |> LazyHTML.query(~s(meta[name="twitter:card"])) |> LazyHTML.attribute("content")
  end

  test "the card image is served", %{conn: conn} do
    conn = get(conn, "/icons/social-card.png")
    assert conn.status == 200
  end
end
