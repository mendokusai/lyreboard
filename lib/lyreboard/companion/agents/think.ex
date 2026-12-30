defmodule Lyreboard.Companion.Agents.Think do
  @moduledoc """
  Agent Template: the margin agent's think-through pass (no web).

  Sonnet works the question with tools over the owner's own notes
  (`search_notes`, `read_note`), answers what it can, and proposes web
  searches for the rest. The owner approves searches before any run.
  """
  alias Lyreboard.Companion.{Models, Response}
  alias Lyreboard.Notes

  @model "anthropic:claude-sonnet-5-6"
  # Each turn re-sends the growing conversation, so turns drive cost.
  @max_turns 4

  @system """
  You are the margin agent in a technical writer's personal notes. They
  flagged a line to look into. First check their own notes with the tools
  (they often wrote about it before): at most two searches, and read a note
  only if a snippet looks relevant. Then answer what you can in at most
  80 words, plainly. Start with the answer itself. Don't say what you
  couldn't find or can't do (that the notes don't mention it, that you
  can't see live data): the searches you propose cover that. Mention a note
  by title only when it helped, and say briefly what you're unsure of.
  Finally propose up to 3 web searches that would settle the rest (empty if
  none are needed). Never invent facts or sources.

  Pictures from the note may be attached: read them when the question is
  about them (they can't be searched for). When the writer asks for to-dos,
  or the answer is naturally a list of things to do (a photographed list,
  say), also give those items in todos, short, one per item, in order;
  otherwise todos is empty.
  """

  @schema %{
    type: "object",
    properties: %{
      answer: %{type: "string"},
      queries: %{type: "array", items: %{type: "string"}},
      todos: %{type: "array", items: %{type: "string"}}
    },
    required: ["answer", "queries", "todos"],
    additionalProperties: false
  }

  @tools [
    %{
      name: "search_notes",
      description:
        "Search the writer's other notes by keywords. Returns matching notes with id, title and a snippet.",
      input_schema: %{
        type: "object",
        properties: %{query: %{type: "string", description: "keywords"}},
        required: ["query"]
      }
    },
    %{
      name: "read_note",
      description: "Read one of the writer's notes in full, by id (from search_notes).",
      input_schema: %{type: "object", properties: %{id: %{type: "integer"}}, required: ["id"]}
    }
  ]

  @spec run(String.t(), String.t(), integer() | nil, String.t() | nil, Lyreboard.Space.t()) ::
          {:ok, %{answer: String.t(), queries: [String.t()]}} | {:error, term()}
  def run(line, context, note_id, focus, space, opts \\ []) when is_binary(space) do
    pictures = Keyword.get(opts, :pictures, [])
    note_tools? = Keyword.get(opts, :note_tools, true)

    {:ok, {provider, model}} = Models.resolve(@model)

    request =
      Map.merge(Response.fallbacks(), %{
        model: model,
        max_tokens: 4_000,
        system: @system,
        # Sonnet 5.6 always thinks; medium effort keeps that proportionate
        # (thinking is billed as output and counts toward max_tokens).
        output_config: %{effort: "medium", format: %{type: "json_schema", schema: @schema}},
        messages: [
          %{
            role: "user",
            content:
              pictures ++
                [
                  %{
                    type: "text",
                    text:
                      "<note_context>#{String.slice(context, -3_000, 3_000)}</note_context>\n<line>#{line}</line>" <>
                        focus_tag(focus)
                  }
                ]
          }
        ]
      })
      |> then(&if(note_tools?, do: Map.put(&1, :tools, @tools), else: &1))

    loop(
      provider,
      request,
      Models.config(@model) ++ [agent: :think, space: space],
      {space, note_id},
      if(note_tools?, do: @max_turns, else: 1)
    )
  end

  # When I selected text and asked, the question is about that part.
  defp focus_tag(nil), do: ""

  defp focus_tag(focus),
    do: "\n<focus>#{focus}</focus>\nAnswer about the focus, using the line as context."

  defp loop(_provider, _request, _config, _note_id, 0), do: {:error, :too_many_turns}

  defp loop(provider, request, config, note_id, turns) do
    # Last turn: tools off, so it has to answer with what it found.
    request =
      if turns == 1 and Map.has_key?(request, :tools),
        do: Map.put(request, :tool_choice, %{type: "none"}),
        else: request

    with {:ok, response} <- provider.request(request, config) do
      case response do
        %{"stop_reason" => reason, "content" => content}
        when reason in ["tool_use", "pause_turn"] ->
          request = %{request | messages: next_messages(request.messages, content, note_id)}
          loop(provider, request, config, note_id, turns - 1)

        _ ->
          final(response)
      end
    end
  end

  # Append the assistant turn and, if it called tools, their results.
  defp next_messages(messages, content, note_id) do
    results = for %{"type" => "tool_use"} = call <- content, do: tool_result(call, note_id)
    messages = messages ++ [%{role: "assistant", content: content}]
    if results == [], do: messages, else: messages ++ [%{role: "user", content: results}]
  end

  defp final(response) do
    case Response.json(response) do
      {:ok, %{"answer" => answer, "queries" => queries} = map} when is_list(queries) ->
        todos =
          map |> Map.get("todos", []) |> List.wrap() |> Enum.filter(&is_binary/1) |> Enum.take(50)

        {:ok,
         %{
           answer: answer,
           queries: queries |> Enum.filter(&is_binary/1) |> Enum.take(3),
           todos: todos
         }}

      {:ok, _} ->
        {:error, :unparseable}

      error ->
        error
    end
  end

  defp tool_result(%{"id" => id, "name" => name, "input" => input}, note_id) do
    %{type: "tool_result", tool_use_id: id, content: run_tool(name, input, note_id)}
  end

  # Tools only ever see the note's own space, whatever the model asks for.
  defp run_tool("search_notes", %{"query" => query}, {space, note_id}) do
    case Notes.search(space, query, exclude: note_id, limit: 5) do
      [] -> "No matching notes."
      notes -> Enum.map_join(notes, "\n", fn n -> "id #{n.id}: #{n.title} — #{n.snippet}" end)
    end
  end

  defp run_tool("read_note", %{"id" => id}, {space, _note_id}) do
    case Notes.get_note(space, id) do
      nil -> "No note with id #{id}."
      note -> "# #{Notes.Note.display_title(note)}\n\n#{String.slice(note.body, 0, 4_000)}"
    end
  end

  defp run_tool(name, _input, _), do: "Unknown tool #{name}."
end
