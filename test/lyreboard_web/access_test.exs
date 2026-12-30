defmodule LyreboardWeb.AccessTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  require Phoenix.ChannelTest
  import Phoenix.ChannelTest, only: [subscribe_and_join: 3]
  alias Lyreboard.{Notes, Space}
  alias LyreboardWeb.{Access, NoteChannel, UserSocket}

  setup do
    {:ok, mine} = Notes.create_note(Space.owner(), %{title: "Private", body: "zanzibarquokka"})
    %{mine: mine}
  end

  describe "pages" do
    @tag :anonymous
    test "without a session, every notes page goes to the welcome page", %{conn: conn, mine: mine} do
      for path <- ["/", "/notes/#{mine.id}", "/notes/#{mine.id}/work"] do
        assert {:error, {:redirect, %{to: "/welcome"}}} = live(conn, path)
      end

      {:ok, view, _} = live(conn, ~p"/welcome")
      assert has_element?(view, "#welcome")
    end

    @tag :anonymous
    test "a tampered or unknown space in the session is treated as no session", %{conn: conn} do
      conn = init_test_session(conn, %{space: "admin"})
      assert {:error, {:redirect, %{to: "/welcome"}}} = live(conn, ~p"/")
    end

    @tag space: "demo:visitor-1"
    test "a demo visitor sees only their own notes and can't open the owner's", %{
      conn: conn,
      mine: mine
    } do
      {:ok, view, _html} = live(conn, ~p"/")
      refute has_element?(view, "#notes li", "Private")
      assert has_element?(view, "#empty-notes")
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/notes/#{mine.id}") end
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/notes/#{mine.id}/work") end
    end

    test "the owner's page carries a socket token for the owner's space", %{conn: conn} do
      html = conn |> get(~p"/") |> html_response(200)

      [token] =
        html
        |> LazyHTML.from_document()
        |> LazyHTML.query("meta[name=socket-token]")
        |> LazyHTML.attribute("content")

      assert {:ok, %{space: "owner", session: "test-session"}} = Access.verify_socket_token(token)
    end

    @tag :anonymous
    test "no session, no socket token", %{conn: conn} do
      doc = conn |> get(~p"/welcome") |> html_response(200) |> LazyHTML.from_document()
      assert doc |> LazyHTML.query("meta[name=socket-token]") |> Enum.count() == 0
    end
  end

  # A session that exists on the server (as Access.sign_in/2 would record).
  defp server_session(id, space) do
    Lyreboard.Repo.insert_all("sessions", [
      %{id: id, space: space, inserted_at: DateTime.utc_now()}
    ])

    id
  end

  describe "collaboration socket" do
    test "refuses to connect without a valid token" do
      assert :error = Phoenix.ChannelTest.connect(UserSocket, %{})
      assert :error = Phoenix.ChannelTest.connect(UserSocket, %{"token" => "forged"})
      bad = Access.socket_token(LyreboardWeb.Endpoint, "admin", "s1")
      assert :error = Phoenix.ChannelTest.connect(UserSocket, %{"token" => bad})
      # tokens from before sessions were named (a bare space) no longer work
      old = Phoenix.Token.sign(LyreboardWeb.Endpoint, "collab socket", "owner")
      assert :error = Phoenix.ChannelTest.connect(UserSocket, %{"token" => old})
    end

    test "a demo socket can't join the owner's note", %{mine: mine} do
      token =
        Access.socket_token(
          LyreboardWeb.Endpoint,
          Space.demo("v1"),
          server_session("s1", Space.demo("v1"))
        )

      {:ok, socket} = Phoenix.ChannelTest.connect(UserSocket, %{"token" => token})
      assert socket.assigns.space == "demo:v1"

      assert {:error, %{reason: "not_found"}} =
               subscribe_and_join(socket, NoteChannel, "note:#{mine.id}")
    end

    test "the owner's socket can", %{mine: mine} do
      token =
        Access.socket_token(
          LyreboardWeb.Endpoint,
          Space.owner(),
          server_session("s1", Space.owner())
        )

      {:ok, socket} = Phoenix.ChannelTest.connect(UserSocket, %{"token" => token})
      assert UserSocket.id(socket) == "session_socket:s1"
      assert {:ok, _, _} = subscribe_and_join(socket, NoteChannel, "note:#{mine.id}")
    end
  end

  describe "signing out" do
    test "is a DELETE (a third-party page can't sign you out with a GET)", %{conn: conn} do
      after_get = get(conn, "/sign-out")
      assert after_get.status == 404
      # the session wasn't dropped
      refute Map.get(after_get.private, :plug_session_info) == :drop
    end

    test "disconnects this session's live connections and editors", %{conn: conn} do
      LyreboardWeb.Endpoint.subscribe("session_socket:test-session")
      LyreboardWeb.Endpoint.subscribe("session_live:test-session")
      conn = delete(conn, ~p"/sign-out")
      assert redirected_to(conn) == "/welcome"

      assert_receive %Phoenix.Socket.Broadcast{
        topic: "session_socket:test-session",
        event: "disconnect"
      }

      assert_receive %Phoenix.Socket.Broadcast{
        topic: "session_live:test-session",
        event: "disconnect"
      }

      assert {:error, {:redirect, %{to: "/welcome"}}} = live(recycle(conn), ~p"/")
    end

    test "a copy of the cookie stops working once the session is signed out", %{conn: conn} do
      copy = conn
      conn = delete(conn, ~p"/sign-out")
      assert redirected_to(conn) == "/welcome"
      # the copied cookie still names the old session id, which no longer exists
      assert {:error, {:redirect, %{to: "/welcome"}}} = live(copy, ~p"/")
      assert copy |> get(~p"/auth/socket-token") |> json_response(401)
    end

    test "a socket token for a signed-out session is refused", %{conn: conn} do
      token = Access.socket_token(LyreboardWeb.Endpoint, Space.owner(), "test-session")
      assert {:ok, _} = Access.verify_socket_token(token)
      delete(conn, ~p"/sign-out")
      assert :error = Access.verify_socket_token(token)
    end

    @tag :anonymous
    test "a session from before sessions were named is treated as signed out", %{conn: conn} do
      conn = init_test_session(conn, %{space: "owner"})
      assert {:error, {:redirect, %{to: "/welcome"}}} = live(conn, ~p"/")
    end
  end

  describe "socket token refresh (for long-open editors)" do
    test "a signed-in session gets a fresh token", %{conn: conn} do
      %{"token" => token} = conn |> get(~p"/auth/socket-token") |> json_response(200)
      assert {:ok, %{space: "owner", session: "test-session"}} = Access.verify_socket_token(token)
    end

    @tag :anonymous
    test "anyone else gets 401", %{conn: conn} do
      assert conn |> get(~p"/auth/socket-token") |> json_response(401)
    end
  end

  describe "sign out in the menu" do
    test "is a DELETE link that ends the session", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/")
      assert has_element?(view, "#sign-out[href='/sign-out'][data-method=delete]")
      conn = delete(conn, ~p"/sign-out")
      assert redirected_to(conn) == "/welcome"
      assert {:error, {:redirect, %{to: "/welcome"}}} = live(recycle(conn), ~p"/")
    end
  end

  describe "dev login" do
    @tag :anonymous
    test "is refused unless explicitly enabled", %{conn: conn} do
      Application.delete_env(:lyreboard, :dev_login)
      assert conn |> get(~p"/dev/login") |> response(404)
    end

    @tag :anonymous
    test "signs in when enabled (test and local only)", %{conn: conn} do
      Application.put_env(:lyreboard, :dev_login, true)
      on_exit(fn -> Application.delete_env(:lyreboard, :dev_login) end)
      conn = get(conn, ~p"/dev/login")
      assert redirected_to(conn) == "/"
      assert get_session(conn, :space) == "owner"
      assert is_binary(get_session(conn, :session_id))
    end
  end
end
