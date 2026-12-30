defmodule Lyreboard.DemoTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.Companion.VocabularyServer
  alias Lyreboard.{Demo, Margin, Notes, Space}

  test "a new visitor gets a seeded sandbox, once" do
    space = Space.demo("visitor-1")
    :ok = Demo.seed(space)
    notes = Notes.list_notes(space)
    assert length(notes) >= 3
    # an issue with tasks, one done, so the list shows labels and the filter
    assert %{status: "doing", todos: [%{"done" => true}, _, _]} =
             Enum.find(notes, &(&1.status != nil))

    assert Enum.any?(notes, &(&1.body =~ "Q?"))
    assert Enum.any?(notes, &(&1.body =~ "recieve"))
    # a margin card is already waiting, so the agent shows up without effort
    assert Enum.any?(notes, fn n -> Margin.list(n.id) |> Enum.any?(&(&1.status == "offered")) end)

    :ok = Demo.seed(space)
    assert length(Notes.list_notes(space)) == length(notes)
  end

  test "seeding never touches the owner's space" do
    :ok = Demo.seed(Space.demo("visitor-1"))
    assert Notes.list_notes(Space.owner()) == []
    assert_raise FunctionClauseError, fn -> Demo.seed(Space.owner()) end
  end

  test "sandboxes older than a day are wiped; the owner's notes never are" do
    {:ok, mine} = Notes.create_note(Space.owner(), %{title: "Mine"})
    old = Space.demo("old")
    fresh = Space.demo("fresh")
    :ok = Demo.seed(old)
    :ok = Demo.seed(fresh)

    two_days_ago = DateTime.add(DateTime.utc_now(), -2, :day)

    for n <- Notes.list_notes(old),
        do: Lyreboard.Repo.update!(Ecto.Changeset.change(n, updated_at: two_days_ago))

    Lyreboard.Repo.update!(Ecto.Changeset.change(mine, updated_at: two_days_ago))

    assert Demo.sweep() >= 2
    assert Notes.list_notes(old) == []
    assert Notes.list_notes(fresh) != []
    assert Notes.get_note(Space.owner(), mine.id)
  end

  test "the demo vocabulary is everyday, and the Start here hints really complete" do
    space = Space.demo("v1")
    assert VocabularyServer.suggest(space, "the fer") == "ry"
    assert VocabularyServer.suggest(space, "Pack the ") != nil
    refute VocabularyServer.suggest(space, "The GenSer") == "ver"
  end
end
