defmodule Lyreboard.ScopingTest do
  @moduledoc """
  The owner's notes must be unreachable from a demo visitor's space, through
  every path: lists, lookups, search, the margin agent's tools, type-ahead.
  A secret word planted in an owner note must never come back.
  """
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.Companion.Agents.Think
  alias Lyreboard.Companion.{ProviderMock, VocabularyServer}
  alias Lyreboard.{Notes, Space}

  setup :set_mox_global
  setup :verify_on_exit!

  @secret "zanzibarquokka"
  @demo Space.demo("visitor-1")

  setup do
    {:ok, mine} =
      Notes.create_note(Space.owner(), %{
        title: "Private",
        body: "The #{@secret} plan. The #{@secret} plan again. #{@secret} forever."
      })

    {:ok, theirs} = Notes.create_note(@demo, %{title: "Demo note", body: "hello from the demo"})
    VocabularyServer.rebuild_now()
    %{mine: mine, theirs: theirs}
  end

  test "lists and lookups stay in their space", %{mine: mine, theirs: theirs} do
    assert [%{id: id}] = Notes.list_notes(@demo)
    assert id == theirs.id
    assert Notes.get_note(@demo, mine.id) == nil
    assert_raise Ecto.NoResultsError, fn -> Notes.get_note!(@demo, mine.id) end
    assert Notes.get_note(Space.owner(), mine.id)
    refute Enum.any?(Notes.list_notes(Space.owner()), &(&1.id == theirs.id))
  end

  test "another demo visitor can't see this visitor's notes", %{theirs: theirs} do
    other = Space.demo("visitor-2")
    assert Notes.list_notes(other) == []
    assert Notes.get_note(other, theirs.id) == nil
  end

  test "search and the type-ahead corpus never include the owner's words" do
    assert Notes.search(@demo, @secret) == []
    refute @demo |> Notes.all_texts() |> Enum.join(" ") =~ @secret
    assert [_] = Notes.search(Space.owner(), @secret)
  end

  test "demo type-ahead never completes the owner's words" do
    assert VocabularyServer.suggest(Space.owner(), "The zanzib") == "arquokka"
    assert VocabularyServer.suggest(@demo, "The zanzib") == nil
    refute @secret in VocabularyServer.top_words(@demo)
  end

  test "the margin agent's tools can't reach owner notes from a demo note, even if asked", %{
    mine: mine
  } do
    ProviderMock
    |> expect(:request, fn _req, _ ->
      {:ok,
       %{
         "stop_reason" => "tool_use",
         "content" => [
           %{
             "type" => "tool_use",
             "id" => "a",
             "name" => "read_note",
             "input" => %{"id" => mine.id}
           },
           %{
             "type" => "tool_use",
             "id" => "b",
             "name" => "search_notes",
             "input" => %{"query" => @secret}
           }
         ]
       }}
    end)
    |> expect(:request, fn req, _ ->
      %{role: "user", content: results} = List.last(req.messages)
      for r <- results, do: refute(r.content =~ @secret)

      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => ~s({"answer":"nothing","queries":[]})}]
       }}
    end)

    assert {:ok, _} = Think.run("tell me the plan", "", nil, nil, @demo)
  end
end
