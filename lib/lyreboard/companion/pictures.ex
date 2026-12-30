defmodule Lyreboard.Companion.Pictures do
  @moduledoc """
  Pictures from a note, as Messages API image blocks, so the agents can see
  them (Claude reads images directly, handwriting included). Only pictures
  the space may load are used: a picture from another space is skipped, as
  `Lyreboard.Images.fetch/2` refuses it.
  """
  alias Lyreboard.Images

  @doc "Image blocks for up to `max` picture addresses (`/images/<id>`) in `space`."
  def blocks(space, srcs, max \\ 2)

  def blocks(space, srcs, max) when is_list(srcs) do
    srcs
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.take(max)
    |> Enum.flat_map(fn src ->
      case block(space, src) do
        {:ok, block} -> [block]
        :error -> []
      end
    end)
  end

  def blocks(_space, _srcs, _max), do: []

  @doc "One picture as an image block, if the space may load it."
  def block(space, "/images/" <> id) do
    with {:ok, image, path} <- Images.fetch(space, id),
         {:ok, bytes} <- File.read(path) do
      {:ok,
       %{
         type: "image",
         source: %{type: "base64", media_type: image.content_type, data: Base.encode64(bytes)}
       }}
    else
      _ -> :error
    end
  end

  def block(_space, _src), do: :error
end
