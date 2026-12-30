defmodule LyreboardWeb.ImageController do
  @moduledoc "Upload an image into a note, and load one (only within its space)."
  use LyreboardWeb, :controller

  alias Lyreboard.Budget.Message

  alias Lyreboard.Images
  alias LyreboardWeb.Access

  def create(conn, %{"note_id" => note_id, "image" => %Plug.Upload{path: path}}) do
    with {:ok, space, _session} <- Access.signed_in(get_session(conn)) || :signed_out,
         {:ok, bytes} <- File.read(path),
         {:ok, image} <- Images.store(space, note_id, bytes) do
      conn |> put_status(:created) |> json(%{url: ~p"/images/#{image.id}"})
    else
      :error ->
        error(conn, :unauthorized, "signed_out")

      {:error, :not_found} ->
        error(conn, :not_found, "not_found")

      {:error, :not_allowed} ->
        error(conn, :forbidden, "not_allowed")

      {:error, :budget_exhausted} ->
        # only reachable signed in, so the session has a space
        space = get_session(conn, :space)

        conn
        |> put_status(:too_many_requests)
        |> json(%{
          error: "budget_exhausted",
          message: Message.for(space, :image)
        })

      {:error, :too_large} ->
        error(conn, :request_entity_too_large, "too_large")

      {:error, _} ->
        error(conn, :unprocessable_entity, "not_an_image")
    end
  end

  def create(conn, _params), do: error(conn, :unprocessable_entity, "no_image")

  def show(conn, %{"id" => id}) do
    with {:ok, space, _session} <- Access.signed_in(get_session(conn)),
         {:ok, image, path} <- Images.fetch(space, id) do
      conn
      |> put_resp_content_type(image.content_type, nil)
      |> put_resp_header("cache-control", "private, max-age=31536000, immutable")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("content-disposition", "inline")
      |> send_file(200, path)
    else
      _ -> conn |> put_status(:not_found) |> text("Not found")
    end
  end

  defp error(conn, status, reason), do: conn |> put_status(status) |> json(%{error: reason})
end
