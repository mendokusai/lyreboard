defmodule Lyreboard.MarginTest do
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.Companion.ProviderMock
  alias Lyreboard.{Margin, Notes}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    {:ok, note} =
      Notes.create_note("owner", %{title: "Ideas", body: "should look into SQLite WAL"})

    Phoenix.PubSub.subscribe(Lyreboard.PubSub, Margin.topic(note.id))
    %{note: note}
  end

  defp json(map),
    do:
      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => Jason.encode!(map)}]
       }}

  test "a line worth a note is offered once, with its to-do ready", %{note: note} do
    expect(ProviderMock, :request, 1, fn req, _ ->
      assert req.model == "claude-haiku-5-5"
      json(%{worth: true, note: "look into that?", todo: "Look into SQLite WAL"})
    end)

    :ok = Margin.notice(note.id, "should look into SQLite WAL", "context")

    assert_receive {:margin,
                    %{
                      status: "offered",
                      prompt: "look into that?",
                      anchor: "should look into SQLite WAL"
                    } = m},
                   1_000

    # the same line again: no second model call, no second note
    :ok = Margin.notice(note.id, "should look into SQLite WAL", "context")
    refute_receive {:margin, _}, 200
    assert [%{id: id}] = Margin.list(note.id)
    assert id == m.id
  end

  test "most lines are left alone (and never show up as agent work)", %{note: note} do
    expect(ProviderMock, :request, fn _, _ -> json(%{worth: false, note: "", todo: ""}) end)
    :ok = Margin.notice(note.id, "bought milk and bread today", "")
    refute_receive {:margin, _}, 300
    assert Margin.list(note.id) == []
    assert Margin.work(note.id) == []
  end

  test "asking about a selection keeps what I selected and sends it to the agent", %{note: note} do
    expect(ProviderMock, :request, fn req, _ ->
      [%{content: blocks}] = req.messages
      # (the question is a list of blocks: any pictures, then the text)
      [%{type: "text", text: content}] = blocks
      assert content =~ "<focus>WAL mode</focus>"
      assert content =~ "<line>should look into SQLite WAL mode</line>"
      json(%{answer: "WAL is a journal mode.", queries: []})
    end)

    assert {:ok, %{kind: "question", focus: "WAL mode"}} =
             Margin.ask(note.id, "should look into SQLite WAL mode", "", "WAL mode")

    assert_receive {:margin, %{status: "proposed", focus: "WAL mode"}}, 1_000
  end

  test "a card follows its line when I edit it", %{note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into SQLite WAL mdoe", "look?", "X")

    assert {:ok, %{anchor: "should look into SQLite WAL mode"}} =
             Margin.reanchor(m.id, "should look into SQLite WAL mode")

    assert [%{anchor: "should look into SQLite WAL mode", status: "offered"}] =
             Margin.list(note.id)
  end

  test "show your work: everything the agents did, newest first, dismissed included; dismissed can be restored",
       %{note: note} do
    {:ok, a} = Margin.offer(note.id, "first line here", "look?", "A")
    {:ok, b} = Margin.offer(note.id, "second line here", "check?", "B")

    {:ok, b} =
      Margin.update(b, %{
        status: "answered",
        answer: "think",
        research: "found it",
        sources: [%{"url" => "u", "title" => "t"}]
      })

    {:ok, _} = Margin.finish(b.id, "dismissed")
    {:ok, _} = Margin.respond(a.id, "no")

    assert [%{id: bid, status: "dismissed", answer: "think", research: "found it"}, %{id: aid}] =
             Margin.work(note.id)

    assert {bid, aid} == {b.id, a.id}

    assert {:ok, %{status: "answered"}} = Margin.restore(b.id)
    assert {:ok, %{status: "offered"}} = Margin.restore(a.id)
    assert length(Margin.list(note.id)) == 2
  end

  test "To-do and No close the note; To-do hands back the checklist text", %{note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into WAL", "look into that?", "Look into WAL")
    assert {:ok, %{todo: "Look into WAL"}} = Margin.respond(m.id, "todo")
    assert_receive {:margin, %{id: id, status: "todo"}} when id == m.id

    {:ok, m2} = Margin.offer(note.id, "maybe ponies", "ponies?", "Ponies")
    assert {:ok, _} = Margin.respond(m2.id, "no")
    assert_receive {:margin, %{status: "dismissed"}}
    assert Margin.list(note.id) == []
  end

  test "Yes runs the think pass (Sonnet): an answer and proposed searches", %{note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into WAL", "look into that?", "Look into WAL")

    expect(ProviderMock, :request, fn req, _ ->
      assert req.model == "claude-sonnet-5-6"
      assert Enum.any?(req.tools, &(&1.name == "search_notes"))

      json(%{
        answer: "WAL lets readers and a writer work at once.",
        queries: ["sqlite wal mode tradeoffs"]
      })
    end)

    assert {:ok, %{status: "thinking"}} = Margin.respond(m.id, "yes")
    assert_receive {:margin, %{status: "thinking"}}

    assert_receive {:margin,
                    %{
                      status: "proposed",
                      answer: "WAL lets" <> _,
                      queries: ["sqlite wal mode tradeoffs"]
                    }},
                   1_000
  end

  test "Q? lines go straight to thinking", %{note: note} do
    expect(ProviderMock, :request, fn _, _ ->
      json(%{answer: "Small horses.", queries: ["pony vs horse"]})
    end)

    assert {:ok, %{kind: "question"}} = Margin.ask(note.id, "Q? what about ponies?", "")
    assert_receive {:margin, %{status: "proposed", kind: "question"}}, 1_000
  end

  test "approved searches are researched on the web and come back cited", %{note: note} do
    {:ok, m} = Margin.offer(note.id, "Q? ponies", nil, nil)

    {:ok, m} =
      Margin.update(m, %{status: "proposed", answer: "Small horses.", queries: ["pony height"]})

    expect(ProviderMock, :request, fn req, _ ->
      assert [%{type: "web_search_20260209"}] = req.tools
      assert req.messages |> hd() |> Map.get(:content) =~ "pony height"

      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [
           %{
             "type" => "text",
             "text" => "Ponies stand under 14.2 hands.",
             "citations" => [
               %{
                 "type" => "web_search_result_location",
                 "url" => "https://ex.org/p",
                 "title" => "Ponies"
               }
             ]
           }
         ]
       }}
    end)

    assert {:ok, %{status: "researching"}} = Margin.approve(m.id, ["pony height"])

    assert_receive {:margin,
                    %{
                      status: "answered",
                      # the thinking answer is kept; the web answer sits beside it
                      answer: "Small horses.",
                      research: "Ponies stand under 14.2 hands.",
                      sources: [%{"url" => "https://ex.org/p", "title" => "Ponies"}]
                    }},
                   1_000
  end

  test "a failing model marks the note failed instead of crashing", %{note: note} do
    {:ok, m} = Margin.offer(note.id, "x y z", "look?", "X")
    expect(ProviderMock, :request, fn _, _ -> {:error, {:api, 529, %{}}} end)
    {:ok, _} = Margin.respond(m.id, "yes")
    assert_receive {:margin, %{status: "failed"}}, 1_000
  end
end
