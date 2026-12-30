defmodule LyreboardWeb.ImageControllerTest do
  use LyreboardWeb.ConnCase, async: false

  alias Lyreboard.{Images, Notes, Space}

  @png File.read!("test/support/fixtures/feather.png")

  setup do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Pics"})
    %{note: note}
  end

  defp upload(conn, note_id, path \\ "test/support/fixtures/feather.png") do
    post(conn, ~p"/notes/#{note_id}/images", %{
      "image" => %Plug.Upload{path: path, filename: "feather.png", content_type: "image/png"}
    })
  end

  test "the owner uploads an image and gets back where to load it", %{conn: conn, note: note} do
    %{"url" => "/images/" <> id} = conn |> upload(note.id) |> json_response(201)
    conn = get(conn, ~p"/images/#{id}")
    assert response(conn, 200) == @png
    assert get_resp_header(conn, "content-type") |> hd() =~ "image/png"
    assert get_resp_header(conn, "cache-control") == ["private, max-age=31536000, immutable"]
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
  end

  test "a file that isn't an image is refused", %{conn: conn, note: note} do
    path = Path.join(System.tmp_dir!(), "not-an-image.png")
    File.write!(path, "<svg onload=alert(1)>")
    assert conn |> upload(note.id, path) |> json_response(422)
  end

  @tag space: "demo:visitor-1"
  test "a demo visitor can neither upload to nor load the owner's images", %{
    conn: conn,
    note: note
  } do
    {:ok, image} = Images.store(Space.owner(), note.id, @png)
    assert conn |> upload(note.id) |> json_response(404)
    assert conn |> get(~p"/images/#{image.id}") |> response(404)
  end

  @tag :anonymous
  test "signed out: nothing", %{conn: conn, note: note} do
    {:ok, image} = Images.store(Space.owner(), note.id, @png)
    assert conn |> upload(note.id) |> json_response(401)
    assert conn |> get(~p"/images/#{image.id}") |> response(404)
  end
end
