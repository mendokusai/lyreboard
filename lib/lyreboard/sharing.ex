defmodule Lyreboard.Sharing do
  @moduledoc """
  Share links. A note's owner (or a demo visitor, for their sandbox notes)
  shares a note; anyone with the link becomes a *guest* of that one note
  (space `"share:<id>"`): they can read and co-edit it, without an account,
  for 7 days or until sharing is stopped. Guests never run the agents or add
  images, and can't see any other note.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Notes, Repo, Space}

  @days 7

  defmodule Share do
    @moduledoc false
    use Ecto.Schema

    schema "shares" do
      field :note_id, :integer
      field :token, :string
      field :expires_at, :utc_datetime_usec
      field :stopped_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  @doc "The guest space a share's visitors get."
  def space(%Share{id: id}), do: "share:#{id}"

  @doc "Share a note (returns its active link if there is one)."
  def create(space, note_id) do
    cond do
      Space.guest?(space) -> {:error, :not_allowed}
      note = Notes.get_note(space, note_id) -> {:ok, active_for(note.id) || insert(note.id)}
      true -> {:error, :not_found}
    end
  end

  @doc "The note's active link, if the space may see it."
  def active(space, note_id) do
    if not Space.guest?(space) and Notes.get_note(space, note_id), do: active_for(note_id)
  end

  @doc "A link that still works, by its token."
  def find_active(token) when is_binary(token) do
    Repo.one(
      from s in Share,
        join: n in Notes.Note,
        on: n.id == s.note_id,
        where:
          s.token == ^token and is_nil(s.stopped_at) and s.expires_at > ^now() and
            is_nil(n.deleted_at)
    )
  end

  def find_active(_), do: nil

  @doc "The note a guest space may open (nil once the link stops working)."
  def note("share:" <> id) do
    with {share_id, ""} <- Integer.parse(id),
         %Share{} = share <- Repo.get(Share, share_id),
         true <- is_nil(share.stopped_at) and DateTime.after?(share.expires_at, now()),
         %Notes.Note{deleted_at: nil} = note <- Notes.get_note_internal(share.note_id) do
      note
    else
      _ -> nil
    end
  end

  def note(_), do: nil

  @doc "When a guest space's link stops working."
  def expires_at("share:" <> id) do
    case Integer.parse(id) do
      {share_id, ""} -> Repo.one(from s in Share, where: s.id == ^share_id, select: s.expires_at)
      _ -> nil
    end
  end

  @doc "Stop sharing a note: its links stop working and guests are disconnected."
  def stop(space, note_id) do
    # The note's own space may stop sharing, even after the note is deleted.
    with false <- Space.guest?(space),
         %Notes.Note{space: ^space, id: id} <- Notes.get_note_internal(cast(note_id)) do
      stop_note(id)
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "Stop every link to a note and disconnect its guests (trusted callers)."
  def stop_note(note_id) do
    shares = Repo.all(from s in Share, where: s.note_id == ^note_id and is_nil(s.stopped_at))

    Repo.update_all(from(s in Share, where: s.note_id == ^note_id and is_nil(s.stopped_at)),
      set: [stopped_at: now()]
    )

    guest_spaces = Enum.map(shares, &space/1)
    sessions = Repo.all(from s in "sessions", where: s.space in ^guest_spaces, select: s.id)
    Repo.delete_all(from s in "sessions", where: s.space in ^guest_spaces)

    for session <- sessions do
      LyreboardWeb.Endpoint.broadcast("session_socket:" <> session, "disconnect", %{})
      LyreboardWeb.Endpoint.broadcast("session_live:" <> session, "disconnect", %{})
    end

    :ok
  end

  defp cast(id) when is_integer(id), do: id

  defp cast(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp cast(_), do: nil

  defp active_for(note_id) do
    Repo.one(
      from s in Share,
        where: s.note_id == ^note_id and is_nil(s.stopped_at) and s.expires_at > ^now(),
        order_by: [desc: s.id],
        limit: 1
    )
  end

  defp insert(note_id) do
    token = 24 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

    Repo.insert!(%Share{
      note_id: note_id,
      token: token,
      expires_at: DateTime.add(now(), @days, :day)
    })
  end

  defp now, do: DateTime.utc_now()
end
