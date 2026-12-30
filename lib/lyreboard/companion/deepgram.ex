defmodule Lyreboard.Companion.Deepgram do
  @moduledoc """
  Voice notes: speech to text with Deepgram (Nova-3, pre-recorded), through
  the Fly Sprites Deepgram connector. The connector holds the key; the
  sprite calls the gateway with none.

  Config (`config :lyreboard, Lyreboard.Companion.Deepgram`):
  `base_url` (the gateway, or nil when voice isn't set up), `fake: true` for
  e2e (a fixed transcript), `req_options` (a Req.Test plug in tests).
  """
  alias Lyreboard.Companion.Usage

  @model "nova-3"
  # USD per minute of audio, pay as you go (deepgram.com/pricing, 2026-12-29)
  @per_minute 0.0043
  @fake "Shopping list. We need eggs, sourdough and bin bags."

  def model, do: "deepgram:" <> @model

  @doc "Is voice set up here?"
  def configured? do
    config = config()
    config[:fake] == true or (is_binary(config[:base_url]) and config[:base_url] != "")
  end

  @doc "Cost of `seconds` of audio."
  def cost(seconds) when is_number(seconds), do: seconds / 60 * @per_minute

  @spec transcribe(binary(), String.t(), keyword()) ::
          {:ok, String.t()} | {:error, term()}
  def transcribe(audio, content_type, opts \\ []) when is_binary(audio) do
    config = config()

    result =
      cond do
        config[:fake] == true -> {:ok, @fake, 4.0}
        configured?() -> request(audio, content_type, config)
        true -> {:error, :not_configured}
      end

    with {:ok, text, seconds} <- result do
      Usage.record_audio(:voice, model(), seconds, cost(seconds), opts[:space])
      {:ok, text}
    end
  end

  defp request(audio, content_type, config) do
    [
      url: String.trim_trailing(config[:base_url], "/") <> "/v1/listen",
      params: [model: @model, smart_format: true, punctuate: true],
      headers: [{"content-type", content_type}],
      body: audio,
      receive_timeout: 120_000,
      retry: false
    ]
    |> Keyword.merge(Keyword.get(config, :req_options, []))
    |> Req.post()
    |> case do
      {:ok, %Req.Response{status: 200, body: %{"results" => results} = body}} ->
        text =
          results
          |> get_in(["channels", Access.at(0), "alternatives", Access.at(0), "transcript"])
          |> Kernel.||("")
          |> String.trim()

        {:ok, text, get_in(body, ["metadata", "duration"]) || 0.0}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp config, do: Application.get_env(:lyreboard, __MODULE__, [])
end
