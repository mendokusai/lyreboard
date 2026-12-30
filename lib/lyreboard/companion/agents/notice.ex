defmodule Lyreboard.Companion.Agents.Notice do
  @moduledoc """
  Agent Template: decides whether a finished line deserves a margin note.
  Runs on every finished line, so it is cheap (Haiku, low effort) and says no
  to almost everything.
  """
  alias Lyreboard.Companion.{Models, Response}

  @model "anthropic:claude-haiku-5-5"

  @system """
  You are a quiet margin companion in a technical writer's personal notes.
  You see one line they just finished, with some surrounding text for context.
  Offer a margin note ONLY when the line contains an open question, an
  uncertain claim worth checking, or an intention to find something out
  ("should look into", "not sure if", "need to figure out"). Everything else,
  which is almost every line, gets worth=false.

  If worth=true:
  - note: at most 6 words, lowercase, playful but never misleading, ending
    with "?", e.g. "look into that?", "want me to check?"
  - todo: a short imperative checklist item capturing the intention.
  If worth=false, note and todo are empty strings.
  """

  @schema %{
    type: "object",
    properties: %{worth: %{type: "boolean"}, note: %{type: "string"}, todo: %{type: "string"}},
    required: ["worth", "note", "todo"],
    additionalProperties: false
  }

  @spec run(String.t(), String.t(), keyword()) ::
          {:ok, :skip | %{note: String.t(), todo: String.t()}} | {:error, term()}
  def run(line, context, opts \\ []) do
    {:ok, {provider, model}} = Models.resolve(@model)

    request = %{
      model: model,
      max_tokens: 1_000,
      system: @system,
      output_config: %{effort: "low", format: %{type: "json_schema", schema: @schema}},
      messages: [
        %{
          role: "user",
          content:
            "<context>#{String.slice(context, -2_000, 2_000)}</context>\n<line>#{line}</line>"
        }
      ]
    }

    with {:ok, response} <-
           provider.request(
             request,
             Models.config(@model) ++ [agent: :notice, space: opts[:space]]
           ),
         {:ok, map} <- Response.json(response) do
      case map do
        %{"worth" => true, "note" => note, "todo" => todo} when note != "" ->
          {:ok, %{note: note, todo: todo}}

        _ ->
          {:ok, :skip}
      end
    end
  end
end
