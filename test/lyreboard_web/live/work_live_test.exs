defmodule LyreboardWeb.WorkLiveTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.{Margin, Notes}

  setup do
    {:ok, note} = Notes.create_note("owner", %{title: "Ideas", body: "should look into WAL"})
    %{note: note}
  end

  test "shows everything the agents did, including dismissed findings", %{conn: conn, note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into WAL", "look into that?", "Look into WAL")

    {:ok, m} =
      Margin.update(m, %{
        status: "answered",
        answer: "WAL lets readers and a writer work at once.",
        queries: ["sqlite wal nfs"],
        research: "Not on network filesystems.",
        sources: [%{"url" => "https://sqlite.org/wal.html", "title" => "Write-Ahead Logging"}]
      })

    {:ok, _} = Margin.finish(m.id, "dismissed")

    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}/work")
    item = "#work-#{m.id}"
    assert has_element?(view, item <> " [data-role=line]", "should look into WAL")
    assert has_element?(view, item <> " [data-role=status]", "Dismissed")
    assert has_element?(view, item <> " [data-role=thought]", "WAL lets readers")
    assert has_element?(view, item <> " [data-role=query]", "sqlite wal nfs")
    assert has_element?(view, item <> " [data-role=research]", "Not on network filesystems.")

    assert has_element?(
             view,
             item <> " a[href='https://sqlite.org/wal.html']",
             "Write-Ahead Logging"
           )

    assert has_element?(view, "#back-to-note[href='/notes/#{note.id}']")
  end

  test "a dismissed finding can be brought back to the note", %{conn: conn, note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into WAL", "look?", "X")
    {:ok, _} = Margin.respond(m.id, "no")

    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}/work")
    view |> element("#restore-#{m.id}") |> render_click()
    assert has_element?(view, "#work-#{m.id} [data-role=status]", "Waiting for you")
    assert [%{status: "offered"}] = Margin.list(note.id)
  end

  test "updates live while an agent works", %{conn: conn, note: note} do
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}/work")
    assert has_element?(view, "#work-empty")

    {:ok, m} = Margin.offer(note.id, "fresh line to check", "look?", "X")
    assert has_element?(view, "#work-#{m.id}")
    {:ok, _} = Margin.update(m, %{status: "thinking"})
    assert has_element?(view, "#work-#{m.id} [data-role=status]", "Thinking")
  end

  test "selected-text questions show what was selected", %{conn: conn, note: note} do
    {:ok, m} = Margin.offer(note.id, "should look into WAL mode", nil, nil)

    {:ok, _} =
      Margin.update(m, %{
        kind: "question",
        focus: "WAL mode",
        status: "proposed",
        answer: "A journal mode."
      })

    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}/work")
    assert has_element?(view, "#work-#{m.id} [data-role=focus]", "WAL mode")
  end
end
