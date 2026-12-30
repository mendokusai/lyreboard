defmodule LyreboardWeb.VoiceController do
  @moduledoc "Voice notes: a recording in, its transcript out (only within the note's space)."
  use LyreboardWeb, :controller

  require Logger
  alias Lyreboard.{Budget, Notes, Space}
  alias Lyreboard.Budget.Message
  alias Lyreboard.Companion.Deepgram
  alias LyreboardWeb.Access

  # Two minutes of browser audio is well under this. Deepgram bills by the
  # minute, so it's kept tight: low-bitrate audio packs hours into a few MB.
  @max_bytes 2_000_000

  def create(conn, %{"note_id" => note_id, "audio" => %Plug.Upload{path: path} = upload}) do
    with {:ok, space, _session} <- Access.signed_in(get_session(conn)) || :signed_out,
         :ok <- if(Space.guest?(space), do: :guest, else: :ok),
         %Notes.Note{} <- Notes.get_note(space, note_id) || :not_found,
         :ok <- if(Deepgram.configured?(), do: :ok, else: :not_configured),
         {:ok, %{size: size}} when size <= @max_bytes <- File.stat(path),
         :ok <- Budget.spend(space, :voice),
         {:ok, audio} <- File.read(path),
         {:ok, text} <- Deepgram.transcribe(audio, audio_type(upload), space: space) do
      json(conn, %{text: text})
    else
      :signed_out -> error(conn, :unauthorized, "Sign in first.")
      :error -> error(conn, :unauthorized, "Sign in first.")
      :guest -> error(conn, :forbidden, "Voice notes are for the note's owner.")
      :not_found -> error(conn, :not_found, "That note isn't here.")
      :not_configured -> error(conn, :service_unavailable, "Voice notes aren't set up here.")
      {:ok, %{size: _}} -> error(conn, :request_entity_too_large, "That recording is too long.")
      {:error, :budget_exhausted} -> resting(conn)
      {:error, reason} -> failed(conn, reason)
    end
  end

  def create(conn, _params), do: error(conn, :unprocessable_entity, "No recording came through.")

  defp resting(conn) do
    conn
    |> put_status(:too_many_requests)
    |> json(%{resting: Message.for(get_session(conn, :space), :voice)})
  end

  defp failed(conn, reason) do
    Logger.warning("voice note failed: #{inspect(reason)}")
    error(conn, :bad_gateway, "Couldn't hear that one. Try again?")
  end

  # Browsers record webm/opus (Chrome) or mp4/aac (Safari); Deepgram reads both.
  defp audio_type(%Plug.Upload{content_type: "audio/" <> _ = type}), do: type
  defp audio_type(_), do: "audio/webm"

  defp error(conn, status, message), do: conn |> put_status(status) |> json(%{error: message})
end
