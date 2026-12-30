defmodule Lyreboard.Companion.VocabularyServerTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.Companion.VocabularyServer
  alias Lyreboard.Notes

  test "learns words from note titles and bodies" do
    {:ok, _} =
      Notes.create_note("owner", %{title: "Huon pine", body: "Planed Huon pine smells sweet."})

    :ok = VocabularyServer.rebuild_now()
    assert VocabularyServer.suggest("owner", "Planed Huon pi") == "ne"
  end

  test "learns from new writing after a note is saved" do
    {:ok, note} = Notes.create_note("owner")
    :ok = VocabularyServer.rebuild_now()
    assert VocabularyServer.suggest("owner", "thyla") == nil

    {:ok, _} = Notes.save_content(note.id, <<0>>, "The thylacine is gone.")
    :ok = VocabularyServer.rebuild_now()
    assert VocabularyServer.suggest("owner", "thyla") == "cine"
  end

  test "a note save schedules a rebuild on its own" do
    {:ok, note} = Notes.create_note("owner")
    :ok = VocabularyServer.rebuild_now()
    {:ok, _} = Notes.save_content(note.id, <<0>>, "Quolls hunt at night.")
    assert VocabularyServer.rebuild_pending?()
  end

  test "demo visitors' writing never schedules (or postpones) the owner's rebuild" do
    :ok = VocabularyServer.rebuild_now()
    {:ok, _} = Notes.create_note("demo:v1", %{body: "demo words"})
    refute VocabularyServer.rebuild_pending?()
  end

  test "steady writing can't postpone the rebuild forever" do
    :ok = VocabularyServer.rebuild_now()
    {:ok, note} = Notes.create_note("owner")
    ref = :sys.get_state(VocabularyServer).timer
    {:ok, _} = Notes.save_content(note.id, <<0>>, "more words")
    assert :sys.get_state(VocabularyServer).timer == ref
  end

  test "spelling's never-correct words are ones I've used more than once" do
    {:ok, _} = Notes.create_note("owner", %{body: "GenServer GenServer and a wierd typo"})
    :ok = VocabularyServer.rebuild_now()
    words = VocabularyServer.top_words("owner")
    assert "GenServer" in words
    refute "wierd" in words
  end
end
