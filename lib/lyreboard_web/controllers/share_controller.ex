defmodule LyreboardWeb.ShareController do
  @moduledoc """
  Opening a share link: the visitor becomes a guest of that one note. If
  they can already open the note (its owner, say), they just go there.

  Someone already signed in (the owner, or a demo visitor) is asked first:
  a GET never swaps their session, so a link (or a picture pointing at one)
  can't quietly sign the owner out and into someone else's note.
  """
  use LyreboardWeb, :controller

  alias Lyreboard.{Notes, Sharing}
  alias LyreboardWeb.Access

  def show(conn, %{"token" => token}) do
    case Sharing.find_active(token) do
      nil ->
        conn
        |> put_flash(
          :error,
          "That share link no longer works. Ask whoever sent it for a new one."
        )
        |> redirect(to: ~p"/welcome")

      share ->
        cond do
          can_open?(conn, share) ->
            redirect(conn, to: ~p"/notes/#{share.note_id}")

          signed_in?(conn) ->
            conn
            |> put_resp_header("x-frame-options", "DENY")
            |> render(:confirm, token: token)

          true ->
            conn
            |> Access.sign_in(Sharing.space(share))
            |> redirect(to: ~p"/notes/#{share.note_id}")
        end
    end
  end

  @doc "Confirmed: leave the current session and open the shared note as a guest."
  def accept(conn, %{"token" => token}) do
    case Sharing.find_active(token) do
      nil ->
        conn
        |> put_flash(
          :error,
          "That share link no longer works. Ask whoever sent it for a new one."
        )
        |> redirect(to: ~p"/welcome")

      share ->
        conn
        |> Access.sign_in(Sharing.space(share))
        |> redirect(to: ~p"/notes/#{share.note_id}")
    end
  end

  defp signed_in?(conn), do: match?({:ok, _, _}, Access.signed_in(get_session(conn)))

  # Already able to open the note (its owner, say): no need to become a guest.
  defp can_open?(conn, share) do
    case Access.signed_in(get_session(conn)) do
      {:ok, space, _session} -> Notes.get_note(space, share.note_id) != nil
      :error -> false
    end
  end
end
