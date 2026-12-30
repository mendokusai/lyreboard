defmodule Lyreboard.Companion.Response do
  @moduledoc "Helpers for reading Messages API responses."

  @doc "All text blocks, joined."
  def text(%{"content" => content}),
    do: for(%{"type" => "text", "text" => t} <- content, into: "", do: t)

  def text(_), do: ""

  @doc "Decode a structured-output (JSON) response."
  def json(%{"stop_reason" => "refusal"}), do: {:error, :refusal}
  # Claude 5.6: a rare response that couldn't be made to match the schema.
  def json(%{"stop_reason" => "schema_enforcement_failed"}), do: {:error, :schema_mismatch}

  def json(response) do
    case Jason.decode(text(response)) do
      {:ok, map} when is_map(map) -> {:ok, map}
      _ -> {:error, :unparseable}
    end
  end

  @doc "Request fields that enable Sonnet's server-side fallbacks."
  def fallbacks, do: %{betas: ["server-side-fallback-2026-07-01"], fallbacks: "default"}
end
