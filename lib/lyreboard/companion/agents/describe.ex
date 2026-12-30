defmodule Lyreboard.Companion.Agents.Describe do
  @moduledoc """
  Describe: a short description of a picture, used as its alt text (so
  screen readers can say what it is) and shown to the writer.
  """
  alias Lyreboard.Companion.{Models, Response}

  @model "anthropic:claude-haiku-5-5"

  @system """
  Describe this picture in one plain sentence of at most 20 words, as alt
  text for someone who can't see it. Say what it shows, not that it's a
  picture. If it holds text that matters (a sign, a list), mention it
  briefly. Never guess at people's identities.
  """

  @schema %{
    type: "object",
    properties: %{alt: %{type: "string"}},
    required: ["alt"],
    additionalProperties: false
  }

  def model, do: @model

  @spec run(map(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def run(image_block, opts \\ []) do
    {:ok, {provider, model}} = Models.resolve(@model)

    request = %{
      model: model,
      max_tokens: 400,
      system: @system,
      output_config: %{effort: "low", format: %{type: "json_schema", schema: @schema}},
      messages: [%{role: "user", content: [image_block, %{type: "text", text: "Describe it."}]}]
    }

    with {:ok, response} <-
           provider.request(
             request,
             Models.config(@model) ++ [agent: :describe, space: opts[:space]]
           ),
         {:ok, %{"alt" => alt}} when is_binary(alt) <- Response.json(response),
         alt when alt != "" <- alt |> String.trim() |> String.slice(0, 300) do
      {:ok, alt}
    else
      "" -> {:error, :empty}
      {:ok, _} -> {:error, :unparseable}
      error -> error
    end
  end
end
