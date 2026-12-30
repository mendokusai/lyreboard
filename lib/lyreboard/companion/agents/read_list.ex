defmodule Lyreboard.Companion.Agents.ReadList do
  @moduledoc """
  Read list: a photo of a list (a scribbled shopping list, a whiteboard of
  tasks) becomes to-dos. Claude reads the picture directly through the
  Anthropic connector; there's no separate OCR service.
  """
  alias Lyreboard.Companion.{Models, Response}

  @model "anthropic:claude-sonnet-5-6"

  @system """
  Read the list in this picture: handwritten or printed, a shopping list, a
  to-do list, steps on a whiteboard. Return each item as its own entry, in
  order, as written (fix obvious spelling, drop bullets, numbers and
  checkboxes). Skip headings and anything that isn't an item. If there's no
  list, return found: false and no items. Never invent items.
  """

  @schema %{
    type: "object",
    properties: %{
      found: %{type: "boolean"},
      items: %{type: "array", items: %{type: "string"}}
    },
    required: ["found", "items"],
    additionalProperties: false
  }

  @max_items 50

  def model, do: @model

  @spec run(map(), keyword()) :: {:ok, [String.t()]} | {:error, term()}
  def run(image_block, opts \\ []) do
    {:ok, {provider, model}} = Models.resolve(@model)

    request = %{
      model: model,
      max_tokens: 3_000,
      system: @system,
      output_config: %{effort: "low", format: %{type: "json_schema", schema: @schema}},
      messages: [%{role: "user", content: [image_block, %{type: "text", text: "Read the list."}]}]
    }

    with {:ok, response} <-
           provider.request(
             request,
             Models.config(@model) ++ [agent: :read_list, space: opts[:space]]
           ),
         {:ok, %{"found" => found, "items" => items}} when is_list(items) <-
           Response.json(response) do
      items =
        items
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))
        |> Enum.take(@max_items)

      {:ok, if(found, do: items, else: [])}
    else
      {:ok, _} -> {:error, :unparseable}
      error -> error
    end
  end
end
