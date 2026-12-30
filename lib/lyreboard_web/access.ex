defmodule LyreboardWeb.Access do
  @moduledoc """
  Who may see what. A signed-in session holds a `Lyreboard.Space` ("owner"
  after the owner signs in; "demo:<id>" for a demo visitor) and a random
  session id. Pages require both; the collaboration socket gets a short-lived
  signed token naming the space and the session.

  Sessions are recorded on the server: signing out deletes the record, so the
  cookie (and any copy of it) and its socket tokens stop working, and the
  session's live connections are disconnected. Other devices are untouched.

  Fails closed: no valid space and session id means the welcome page, never
  the owner's notes.
  """
  import Plug.Conn
  import Phoenix.LiveView, only: [redirect: 2]

  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Repo, Space}

  @salt "collab socket"
  # Short-lived; long-open editors fetch a fresh one (GET /auth/socket-token).
  @max_age 60 * 60 * 24

  @doc "Sign a socket token for a space and session."
  def socket_token(endpoint_or_conn, space, session),
    do: Phoenix.Token.sign(endpoint_or_conn, @salt, %{"space" => space, "session" => session})

  @doc "Plug: sign a socket token for the session (rendered in the root layout)."
  def put_socket_token(conn, _opts) do
    case signed_in(get_session(conn)) do
      {:ok, space, session} -> assign(conn, :socket_token, socket_token(conn, space, session))
      :error -> conn
    end
  end

  @doc "The session's space and id, if it is a valid signed-in session."
  def signed_in(%{"space" => space, "session_id" => session})
      when is_binary(space) and is_binary(session) and session != "" do
    if Space.valid?(space) and live_session?(session, space),
      do: {:ok, space, session},
      else: :error
  end

  def signed_in(_session), do: :error

  @doc "Verify a socket token; returns the space and session it was signed for."
  def verify_socket_token(token) when is_binary(token) do
    case Phoenix.Token.verify(LyreboardWeb.Endpoint, @salt, token, max_age: @max_age) do
      {:ok, %{"space" => space, "session" => session}} when is_binary(session) ->
        if Space.valid?(space) and live_session?(session, space),
          do: {:ok, %{space: space, session: session}},
          else: :error

      _ ->
        :error
    end
  end

  def verify_socket_token(_), do: :error

  @doc "Sign a session in to a space (a fresh session id each time)."
  def sign_in(conn, space) do
    true = Space.valid?(space)
    # The session this replaces ends with it (its row would otherwise live on).
    end_session(get_session(conn, :session_id))
    session = 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    now = DateTime.utc_now()
    Repo.insert_all("sessions", [%{id: session, space: space, inserted_at: now}])

    conn
    |> configure_session(renew: true)
    |> put_session(:space, space)
    |> put_session(:session_id, session)
    |> put_session(:live_socket_id, "session_live:" <> session)
  end

  @doc "End the session, and disconnect its live sockets and LiveViews."
  def sign_out(conn) do
    end_session(get_session(conn, :session_id))
    configure_session(conn, drop: true)
  end

  defp end_session(session) when is_binary(session) do
    Repo.delete_all(from s in "sessions", where: s.id == ^session)
    LyreboardWeb.Endpoint.broadcast("session_socket:" <> session, "disconnect", %{})
    LyreboardWeb.Endpoint.broadcast("session_live:" <> session, "disconnect", %{})
  end

  defp end_session(_), do: :ok

  # The session must still exist on the server (signing out deletes it).
  defp live_session?(session, space) do
    Repo.exists?(from s in "sessions", where: s.id == ^session and s.space == ^space)
  end

  @doc "LiveView on_mount: require a signed-in session, assign its space as `:space`."
  def on_mount(:require_space, _params, session, socket) do
    case signed_in(session) do
      {:ok, space, _session} -> {:cont, Phoenix.Component.assign(socket, :space, space)}
      :error -> {:halt, redirect(socket, to: "/welcome")}
    end
  end
end
