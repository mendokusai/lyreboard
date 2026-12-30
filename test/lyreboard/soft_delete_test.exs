defmodule Lyreboard.SoftDeleteTest do
  @moduledoc "Deleted, but not forgotten: a deleted note is hidden everywhere, and can be restored."
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Issues, Notes, Sharing, Space}

  setup do
    {:ok, note} =
      Notes.create_note(Space.owner(), %{title: "Old plan", body: "quokkapicnic ideas"})

    %{note: note}
  end

  test "a deleted note is hidden from lists, lookups, search and the issue views", %{note: note} do
    {:ok, _} = Issues.set_status(Space.owner(), note.id, "open")
    assert {:ok, _} = Notes.soft_delete(Space.owner(), note.id)

    assert Notes.list_notes(Space.owner()) == []
    assert Notes.get_note(Space.owner(), note.id) == nil
    assert_raise Ecto.NoResultsError, fn -> Notes.get_note!(Space.owner(), note.id) end
    assert Notes.search(Space.owner(), "quokkapicnic") == []
    refute Space.owner() |> Notes.all_texts() |> Enum.join(" ") =~ "quokkapicnic"
    assert Issues.board(Space.owner()).open == []
  end

  test "but not forgotten: it's listed as deleted and can be restored", %{note: note} do
    {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
    assert [%{id: id, deleted_at: %DateTime{}}] = Notes.list_deleted(Space.owner())
    assert id == note.id
    assert Notes.get_note_internal(note.id).body =~ "quokkapicnic"

    assert {:ok, %{deleted_at: nil}} = Notes.restore(Space.owner(), note.id)
    assert [%{id: ^id}] = Notes.list_notes(Space.owner())
    assert Notes.list_deleted(Space.owner()) == []
  end

  test "a shared note that's deleted stops opening for guests", %{note: note} do
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
    assert Notes.get_note(Sharing.space(share), note.id) == nil
  end

  test "only the note's own space can delete or restore it; guests can't", %{note: note} do
    assert {:error, :not_found} = Notes.soft_delete(Space.demo("v1"), note.id)
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    assert {:error, :not_allowed} = Notes.soft_delete(Sharing.space(share), note.id)
    {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
    assert {:error, :not_found} = Notes.restore(Space.demo("v1"), note.id)
    assert Notes.list_deleted(Space.demo("v1")) == []
  end
end
