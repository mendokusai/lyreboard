defmodule LyreboardWeb.UserSocket do
  @moduledoc """
  Socket for the collaborative editor (Yjs over Phoenix channels).
  Connecting needs a signed token (rendered into the page for a signed-in
  session); it carries the space whose notes this socket may open.
  """
  use Phoenix.Socket

  channel "note:*", LyreboardWeb.NoteChannel

  @impl true
  def connect(%{"token" => token}, socket, _connect_info) do
    case LyreboardWeb.Access.verify_socket_token(token) do
      {:ok, %{space: space, session: session}} ->
        {:ok, socket |> assign(:space, space) |> assign(:session, session)}

      :error ->
        :error
    end
  end

  def connect(_params, _socket, _connect_info), do: :error

  @impl true
  # Signing out broadcasts "disconnect" to this id (see LyreboardWeb.Access).
  def id(socket), do: "session_socket:#{socket.assigns.session}"
end
