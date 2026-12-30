defmodule Lyreboard.MCP.Tools do
  @moduledoc """
  The tools an agent can use. Each runs in the token's space only: lookups go
  through `Notes.get_note/2`, so another space's note is simply "not found".
  Writes go through the note's live document, so open editors see them at
  once. Text an agent adds arrives as a labelled, foldable block. Deletes are
  soft (restorable).
  """
  alias Lyreboard.{Budget, Collab, Issues, Notes}
  alias Lyreboard.Budget.Message
  alias Lyreboard.Collab.Content
  alias Lyreboard.Notes.Note

  @id %{type: "integer", description: "The note's id (from list_notes or search_notes)."}

  @tools [
    %{
      name: "search_notes",
      title: "Search notes",
      description:
        "Find the user's notes by keywords. Returns id, title, status and a snippet for each.",
      inputSchema: %{type: "object", properties: %{query: %{type: "string"}}, required: ["query"]}
    },
    %{
      name: "list_notes",
      title: "List recent notes",
      description:
        "The user's most recently edited notes, with id, title, issue status and to-do progress.",
      inputSchema: %{
        type: "object",
        properties: %{limit: %{type: "integer", description: "At most this many (default 20)."}}
      }
    },
    %{
      name: "read_note",
      title: "Read a note",
      description: "A note's title, issue status, text and numbered to-dos.",
      inputSchema: %{type: "object", properties: %{id: @id}, required: ["id"]}
    },
    %{
      name: "create_note",
      title: "Create a note",
      description: "Create a note. Each line of body becomes a paragraph.",
      inputSchema: %{
        type: "object",
        properties: %{title: %{type: "string"}, body: %{type: "string"}},
        required: ["title"]
      }
    },
    %{
      name: "append_to_note",
      title: "Add to a note",
      description:
        "Add text at the end of a note, as a labelled block showing it came from you (the user can fold it away).",
      inputSchema: %{
        type: "object",
        properties: %{id: @id, text: %{type: "string"}},
        required: ["id", "text"]
      }
    },
    %{
      name: "replace_in_note",
      title: "Edit a note's text",
      description: "Replace the first occurrence of some exact text in a note.",
      inputSchema: %{
        type: "object",
        properties: %{id: @id, find: %{type: "string"}, replace: %{type: "string"}},
        required: ["id", "find", "replace"]
      }
    },
    %{
      name: "delete_note",
      title: "Delete a note",
      description:
        "Delete a note. Deleting is soft: the user (or you) can restore it with restore_note.",
      inputSchema: %{type: "object", properties: %{id: @id}, required: ["id"]}
    },
    %{
      name: "restore_note",
      title: "Restore a deleted note",
      description: "Bring back a deleted note.",
      inputSchema: %{type: "object", properties: %{id: @id}, required: ["id"]}
    },
    %{
      name: "list_issues",
      title: "List issues",
      description: "Notes that are issues, by status (open, doing, done), with to-do progress.",
      inputSchema: %{
        type: "object",
        properties: %{status: %{type: "string", enum: ["open", "doing", "done"]}}
      }
    },
    %{
      name: "set_issue_status",
      title: "Set an issue's status",
      description:
        "Make a note an issue or move it along: open, doing or done. 'none' makes it a plain note again.",
      inputSchema: %{
        type: "object",
        properties: %{id: @id, status: %{type: "string", enum: ["open", "doing", "done", "none"]}},
        required: ["id", "status"]
      }
    },
    %{
      name: "list_todos",
      title: "List to-dos",
      description: "To-dos across the user's notes, each with its note id and index.",
      inputSchema: %{
        type: "object",
        properties: %{
          open_only: %{type: "boolean", description: "Only unticked ones (default true)."}
        }
      }
    },
    %{
      name: "add_todo",
      title: "Add a to-do",
      description: "Add a to-do (checklist item) to a note.",
      inputSchema: %{
        type: "object",
        properties: %{note_id: @id, text: %{type: "string"}},
        required: ["note_id", "text"]
      }
    },
    %{
      name: "complete_todo",
      title: "Tick a to-do",
      description: "Tick (or untick, with done: false) the to-do at index in a note.",
      inputSchema: %{
        type: "object",
        properties: %{note_id: @id, index: %{type: "integer"}, done: %{type: "boolean"}},
        required: ["note_id", "index"]
      }
    }
  ]

  @names Enum.map(@tools, & &1.name)

  def list, do: @tools
  def known?(name), do: name in @names

  @doc "Run a tool for a token's context (%{space, client_name})."
  def call(%{space: space} = ctx, name, args) do
    case Budget.spend(space, :mcp) do
      :ok -> run(name, args, ctx)
      {:error, :budget_exhausted} -> error(Message.for(space, :mcp))
    end
  rescue
    e in [ArgumentError, KeyError, FunctionClauseError] ->
      error("Bad arguments: #{Exception.message(e)}")
  end

  defp run("search_notes", %{"query" => q}, %{space: space}) do
    fresh_space(space)
    notes = Notes.search(space, q, limit: 10)

    text =
      if notes == [],
        do: "No matching notes.",
        else: Enum.map_join(notes, "\n", &"[#{&1.id}] #{&1.title} — #{&1.snippet}")

    ok(text, %{notes: notes})
  end

  defp run("list_notes", args, %{space: space}) do
    fresh_space(space)

    notes =
      space
      |> Notes.list_notes()
      |> Enum.take(clamp(args["limit"], 20, 100))
      |> Enum.map(&summary/1)

    ok(if(notes == [], do: "No notes yet.", else: Enum.map_join(notes, "\n", &line/1)), %{
      notes: notes
    })
  end

  defp run("read_note", %{"id" => id}, %{space: space}) do
    with %Note{} = note <- fresh(space, id),
         {:ok, pid} <- Collab.ensure_doc(note.id) do
      body = Collab.read(pid, &Content.to_labelled_text/1)

      todos =
        note.todos
        |> Enum.with_index()
        |> Enum.map_join("\n", fn {t, i} -> "#{i}. #{box(t["done"])} #{t["text"]}" end)

      text =
        "# #{Note.display_title(note)}\n" <>
          if(note.status, do: "Status: #{note.status}\n", else: "") <>
          "\n#{body}" <>
          if(todos == "", do: "", else: "\n\nTo-dos:\n#{todos}")

      ok(text, Map.merge(summary(note), %{body: body, todos: note.todos}))
    else
      _ -> not_found(id)
    end
  end

  defp run("create_note", %{"title" => title} = args, %{space: space}) do
    case Notes.create_note(space, %{title: title, body: args["body"] || ""}) do
      {:ok, note} -> ok("Created note #{note.id}: #{Note.display_title(note)}", %{id: note.id})
      _ -> error("Couldn't create the note.")
    end
  end

  defp run("append_to_note", %{"id" => id, "text" => text}, %{space: space, client_name: client})
       when is_binary(text) and text != "" do
    edit(
      space,
      id,
      &Content.append_finding(&1, "Agent · #{client}", text),
      "Added to note #{id}."
    )
  end

  defp run("replace_in_note", %{"id" => id, "find" => find, "replace" => replace}, %{space: space})
       when is_binary(find) and find != "" and is_binary(replace) do
    case edit(space, id, &Content.replace_text(&1, find, replace), "Replaced in note #{id}.") do
      %{isError: true} = err -> err
      ok -> ok
    end
  end

  defp run("delete_note", %{"id" => id}, %{space: space}) do
    case Notes.soft_delete(space, id) do
      {:ok, _} -> ok("Deleted note #{id}. It can be restored with restore_note.")
      _ -> not_found(id)
    end
  end

  defp run("restore_note", %{"id" => id}, %{space: space}) do
    case Notes.restore(space, id) do
      {:ok, _} -> ok("Restored note #{id}.")
      _ -> error("No deleted note #{id}.")
    end
  end

  defp run("list_issues", args, %{space: space}) do
    fresh_space(space)
    board = Issues.board(space)

    statuses =
      if args["status"] in Issues.statuses(), do: [args["status"]], else: Issues.statuses()

    issues =
      for s <- statuses,
          i <- Map.fetch!(board, String.to_existing_atom(s)),
          do: %{id: i.id, title: i.title, status: i.status, done: i.done, total: i.total}

    text =
      if issues == [],
        do: "No issues.",
        else:
          Enum.map_join(
            issues,
            "\n",
            &"[#{&1.id}] #{&1.title} (#{&1.status}, #{&1.done}/#{&1.total} to-dos)"
          )

    ok(text, %{issues: issues})
  end

  defp run("set_issue_status", %{"id" => id, "status" => status}, %{space: space}) do
    case Issues.set_status(space, id, if(status == "none", do: nil, else: status)) do
      {:ok, note} -> ok("Note #{id} is now #{note.status || "a plain note"}.")
      {:error, :invalid_status} -> error("Status must be open, doing, done or none.")
      _ -> not_found(id)
    end
  end

  defp run("list_todos", args, %{space: space}) do
    fresh_space(space)
    todos = Issues.todos(space)
    todos = if args["open_only"] == false, do: todos, else: Enum.reject(todos, & &1.done)

    text =
      if todos == [],
        do: "No to-dos.",
        else: Enum.map_join(todos, "\n", &todo_line/1)

    ok(text, %{todos: todos})
  end

  defp run("add_todo", %{"note_id" => id, "text" => text}, %{space: space})
       when is_binary(text) do
    result(Issues.add_todo(space, id, text), "Added a to-do to note #{id}.", id)
  end

  defp run("complete_todo", %{"note_id" => id, "index" => index} = args, %{space: space})
       when is_integer(index) and index >= 0 do
    done = Map.get(args, "done", true) != false

    result(
      Issues.set_todo(space, id, index, done),
      "#{if done, do: "Ticked", else: "Unticked"} to-do #{index} in note #{id}.",
      id
    )
  end

  defp run(_name, _args, _ctx),
    do:
      error(
        "Missing or invalid arguments. Check the tool's input schema (text must be non-empty text, index a number)."
      )

  # ── helpers ──────────────────────────────────────────────────────────────
  defp edit(space, id, fun, message) do
    with %Note{id: note_id} <- Notes.get_note(space, id),
         {:ok, pid} <- Collab.ensure_doc(note_id),
         :ok <- Collab.edit(pid, fun),
         :ok <- Collab.flush(pid) do
      ok(message)
    else
      {:error, :not_found} when not is_nil(id) -> error("That text isn't in note #{id}.")
      nil -> not_found(id)
      _ -> error("Couldn't change note #{id}.")
    end
  end

  # Save the space's open notes first, so what the agent reads is current.
  defp fresh_space(space),
    do: space |> Notes.list_notes() |> Enum.map(& &1.id) |> Collab.flush_open()

  # The note with its latest edits saved (it may be open in an editor).
  defp fresh(space, id) do
    with %Note{id: note_id} <- Notes.get_note(space, id),
         {:ok, pid} <- Collab.ensure_doc(note_id),
         :ok <- Collab.flush(pid) do
      Notes.get_note(space, note_id)
    end
  end

  defp result(:ok, message, _id), do: ok(message)
  defp result({:error, :empty}, _message, _id), do: error("Give the to-do some text.")
  defp result(_, _message, id), do: not_found(id)

  defp summary(note) do
    %{
      id: note.id,
      title: Note.display_title(note),
      status: note.status,
      todos_done: Enum.count(note.todos, & &1["done"]),
      todos_total: length(note.todos),
      updated_at: note.updated_at
    }
  end

  defp line(n) do
    status = if n.status, do: " (#{n.status})", else: ""
    todos = if n.todos_total > 0, do: " ☐ #{n.todos_done}/#{n.todos_total}", else: ""
    "[#{n.id}] #{n.title}#{status}#{todos}"
  end

  defp box(true), do: "[x]"
  defp box(_), do: "[ ]"

  defp todo_line(t),
    do: "#{box(t.done)} #{t.text} (note #{t.note_id} \"#{t.note_title}\", index #{t.index})"

  defp clamp(n, _default, max) when is_integer(n) and n > 0, do: min(n, max)
  defp clamp(_, default, _max), do: default

  defp ok(text, structured \\ nil) do
    base = %{content: [%{type: "text", text: text}], isError: false}
    if structured, do: Map.put(base, :structuredContent, structured), else: base
  end

  defp error(text), do: %{content: [%{type: "text", text: text}], isError: true}
  defp not_found(id), do: error("No note #{id} here.")
end
