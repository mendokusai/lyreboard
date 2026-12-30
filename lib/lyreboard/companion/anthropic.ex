defmodule Lyreboard.Companion.Anthropic do
  @moduledoc """
  Anthropic Messages API over HTTP (Elixir has no official SDK).

  `base_url` is either a Sprite connector gateway
  (`https://api.sprites.dev/v1/gateway/anthropic/<id>/v1`, key = placeholder;
  the gateway attaches the real credential) or `https://api.anthropic.com` in
  dev.
  `betas` in the request body become the `anthropic-beta` header.
  """
  @behaviour Lyreboard.Companion.Provider

  alias Lyreboard.Companion.Usage

  @version "2026-10-21"

  @impl true
  def request(body, overrides \\ []) do
    # App config underneath (credentials, and the Req.Test plug in tests).
    config = Keyword.merge(config(), overrides)
    base_url = Keyword.get(config, :base_url)
    api_key = Keyword.get(config, :api_key)

    if blank?(base_url) or blank?(api_key) do
      {:error, :not_configured}
    else
      {betas, body} = Map.pop(body, :betas, [])

      headers =
        [{"x-api-key", api_key}, {"anthropic-version", @version}] ++
          if(betas == [], do: [], else: [{"anthropic-beta", Enum.join(betas, ",")}])

      [
        url: messages_url(base_url),
        json: body,
        headers: headers,
        receive_timeout: Keyword.get(config, :receive_timeout, 90_000),
        retry: Keyword.get(config, :retry, :transient)
      ]
      |> Keyword.merge(Keyword.get(config, :req_options, []))
      |> Req.post()
      |> case do
        {:ok, %Req.Response{status: 200, body: decoded}} ->
          record_usage(config, body, decoded)
          {:ok, decoded}

        {:ok, %Req.Response{status: status, body: %{"error" => error}}} ->
          {:error, {:api, status, error}}

        {:ok, %Req.Response{status: status, body: other}} ->
          {:error, {:api, status, other}}

        {:error, exception} ->
          {:error, {:transport, Exception.message(exception)}}
      end
    end
  end

  # Measured, not estimated: every agent call's usage and cost is recorded.
  defp record_usage(config, body, decoded) do
    if agent = Keyword.get(config, :agent),
      do: Usage.record(agent, body[:model], decoded["usage"], config[:space])
  end

  @doc "Runtime config: base_url, api_key and optional req_options."
  def config, do: Application.get_env(:lyreboard, __MODULE__, [])

  # Accept both https://api.anthropic.com and a gateway URL that already ends
  # in /v1 (the Sprite "Anthropic" connector hands out the latter).
  defp messages_url(base_url) do
    base = String.trim_trailing(base_url, "/")
    if String.ends_with?(base, "/v1"), do: base <> "/messages", else: base <> "/v1/messages"
  end

  defp blank?(v), do: v in [nil, ""]
end
