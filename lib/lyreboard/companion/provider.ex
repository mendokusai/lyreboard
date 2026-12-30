defmodule Lyreboard.Companion.Provider do
  @moduledoc """
  An LLM service reached through a Sprite Connector (or directly in dev).
  A provider takes a Messages-API-shaped request map and returns the decoded
  response. Agents never talk HTTP; tests swap in `ProviderMock`.
  """
  @callback request(body :: map(), config :: keyword()) :: {:ok, map()} | {:error, term()}
end
