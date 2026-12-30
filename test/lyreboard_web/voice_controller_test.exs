defmodule LyreboardWeb.VoiceControllerTest do
  use LyreboardWeb.ConnCase, async: false

  import Ecto.Query
  alias Lyreboard.Companion.Deepgram
  alias Lyreboard.Companion.Usage.Call
  alias Lyreboard.{Notes, Repo, Space}

  setup do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Voice"})
    path = Path.join(System.tmp_dir!(), "voice-#{System.unique_integer([:positive])}.webm")
    File.write!(path, "fake opus bytes")
    on_exit(fn -> File.rm(path) end)
    %{note: note, path: path}
  end

  defp record(conn, note_id, path) do
    post(conn, ~p"/notes/#{note_id}/voice", %{
      "audio" => %Plug.Upload{
        path: path,
        filename: "voice.webm",
        content_type: "audio/webm;codecs=opus"
      }
    })
  end

  defp deepgram(transcript, duration \\ 3.5) do
    Req.Test.stub(Deepgram, fn conn ->
      assert conn.request_path == "/v1/listen"
      assert conn.query_string =~ "model=nova-3"
      assert Plug.Conn.get_req_header(conn, "content-type") == ["audio/webm;codecs=opus"]
      # no key from the sprite: the connector holds it
      assert Plug.Conn.get_req_header(conn, "authorization") == []
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      assert body == "fake opus bytes"

      Req.Test.json(conn, %{
        "metadata" => %{"duration" => duration},
        "results" => %{"channels" => [%{"alternatives" => [%{"transcript" => transcript}]}]}
      })
    end)
  end

  test "the owner's recording comes back as text, and its minutes are costed", %{
    conn: conn,
    note: note,
    path: path
  } do
    deepgram("  We need eggs and sourdough. ", 60.0)

    assert %{"text" => "We need eggs and sourdough."} =
             conn |> record(note.id, path) |> json_response(200)

    call = Repo.one!(from c in Call, where: c.agent == "voice")
    assert call.model == "deepgram:nova-3"
    assert_in_delta call.cost_usd, 0.0043, 0.00001
  end

  @tag space: "demo:visitor-1"
  test "a demo visitor can't send voice to the owner's note", %{
    conn: conn,
    note: note,
    path: path
  } do
    assert conn |> record(note.id, path) |> json_response(404)
  end

  @tag space: "demo:visitor-1"
  test "a demo visitor's own note works", %{conn: conn, path: path} do
    {:ok, mine} = Notes.create_note("demo:visitor-1", %{title: "Mine"})
    deepgram("Hello there.")
    assert %{"text" => "Hello there."} = conn |> record(mine.id, path) |> json_response(200)
  end

  test "a share guest can't", %{note: note, path: path} do
    {:ok, share} = Lyreboard.Sharing.create(Space.owner(), note.id)
    guest = Lyreboard.Sharing.space(share)

    Repo.insert_all("sessions", [
      %{id: "guest-session", space: guest, inserted_at: DateTime.utc_now()}
    ])

    conn =
      Phoenix.ConnTest.build_conn()
      |> Phoenix.ConnTest.init_test_session(%{space: guest, session_id: "guest-session"})

    assert conn |> record(note.id, path) |> json_response(403)
  end

  test "at the limit: no Deepgram call, and the friendly message", %{
    conn: conn,
    note: note,
    path: path
  } do
    previous = Application.get_env(:lyreboard, Lyreboard.Budget)
    Application.put_env(:lyreboard, Lyreboard.Budget, Keyword.put(previous, :owner_dollars, 0.0))
    on_exit(fn -> Application.put_env(:lyreboard, Lyreboard.Budget, previous) end)
    Req.Test.stub(Deepgram, fn _ -> flunk("no call") end)

    assert %{"resting" => msg} = conn |> record(note.id, path) |> json_response(429)
    assert is_binary(msg)
  end

  test "Deepgram failing is a plain error, not a crash", %{conn: conn, note: note, path: path} do
    Req.Test.stub(Deepgram, &Plug.Conn.send_resp(&1, 500, "boom"))

    assert %{"error" => "Couldn't hear that one. Try again?"} =
             conn |> record(note.id, path) |> json_response(502)
  end

  test "not set up: says so", %{conn: conn, note: note, path: path} do
    previous = Application.get_env(:lyreboard, Deepgram)
    Application.put_env(:lyreboard, Deepgram, base_url: nil)
    on_exit(fn -> Application.put_env(:lyreboard, Deepgram, previous) end)

    assert %{"error" => "Voice notes aren't set up here."} =
             conn |> record(note.id, path) |> json_response(503)
  end
end
