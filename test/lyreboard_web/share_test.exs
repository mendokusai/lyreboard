defmodule LyreboardWeb.ShareTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  require Phoenix.ChannelTest
  import Phoenix.ChannelTest, only: [subscribe_and_join: 3]
  alias Lyreboard.{Notes, Sharing, Space}
  alias LyreboardWeb.{Access, NoteChannel, UserSocket}

  setup do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Plans", body: "lunch"})
    {:ok, other} = Notes.create_note(Space.owner(), %{title: "Private", body: "secret"})
    %{note: note, other: other}
  end

  test "the owner shares from the note: a link to copy, its expiry, and Stop sharing", %{
    conn: conn,
    note: note
  } do
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}")
    view |> element("#share-button") |> render_click()
    assert has_element?(view, "#share-panel")
    [share] = Lyreboard.Repo.all(Sharing.Share)
    assert has_element?(view, "#share-url[value$='/s/#{share.token}']")
    assert has_element?(view, "#share-panel", "can't run the agents")

    view |> element("#share-stop") |> render_click()
    refute has_element?(view, "#share-panel")
    assert Sharing.find_active(share.token) == nil
  end

  @tag :anonymous
  test "a stranger with the link lands in the note as a guest, with a banner", %{
    conn: conn,
    note: note
  } do
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    conn = get(conn, ~p"/s/#{share.token}")
    assert redirected_to(conn) == "/notes/#{note.id}"
    assert get_session(conn, :space) == Sharing.space(share)

    {:ok, view, _} = live(recycle(conn), ~p"/notes/#{note.id}")
    assert has_element?(view, "#guest-banner", "Shared with you")
    refute has_element?(view, "#share-button")
    refute has_element?(view, "#add-image")
  end

  @tag :anonymous
  test "a guest can't open the owner's other notes, and the list just shows the shared one",
       %{conn: conn, note: note, other: other} do
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    conn = conn |> get(~p"/s/#{share.token}") |> recycle()
    assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/notes/#{other.id}") end
    assert {:error, {:redirect, %{to: to}}} = live(conn, ~p"/")
    assert to == "/notes/#{note.id}"
  end

  @tag :anonymous
  test "an expired or stopped link goes to the welcome page and says so", %{
    conn: conn,
    note: note
  } do
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    :ok = Sharing.stop(Space.owner(), note.id)
    conn = get(conn, ~p"/s/#{share.token}")
    assert redirected_to(conn) == "/welcome"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "no longer works"
  end

  test "the owner following their own link just goes to the note", %{conn: conn, note: note} do
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    conn = get(conn, ~p"/s/#{share.token}")
    assert redirected_to(conn) == "/notes/#{note.id}"
    assert get_session(conn, :space) == Space.owner()
  end

  describe "a guest's live connection" do
    setup %{note: note} do
      {:ok, share} = Sharing.create(Space.owner(), note.id)
      guest = Sharing.space(share)

      Lyreboard.Repo.insert_all("sessions", [
        %{id: "g1", space: guest, inserted_at: DateTime.utc_now()}
      ])

      {:ok, socket} =
        Phoenix.ChannelTest.connect(UserSocket, %{
          "token" => Access.socket_token(LyreboardWeb.Endpoint, guest, "g1")
        })

      %{socket: socket}
    end

    test "joins the shared note only", %{socket: socket, note: note, other: other} do
      assert {:ok, _, _} = subscribe_and_join(socket, NoteChannel, "note:#{note.id}")

      assert {:error, %{reason: "not_found"}} =
               subscribe_and_join(socket, NoteChannel, "note:#{other.id}")
    end

    test "can't use the margin agent", %{socket: socket, note: note} do
      {:ok, _, joined} = subscribe_and_join(socket, NoteChannel, "note:#{note.id}")
      ref = Phoenix.ChannelTest.push(joined, "margin_list", %{})
      Phoenix.ChannelTest.assert_reply(ref, :error, %{reason: "forbidden"})
    end
  end
end
