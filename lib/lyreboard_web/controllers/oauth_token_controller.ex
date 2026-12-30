defmodule LyreboardWeb.OAuthTokenController do
  @moduledoc "The OAuth token endpoint (form-encoded; public clients; RFC 6749 errors)."
  use LyreboardWeb, :controller

  alias Lyreboard.OAuth

  def create(conn, %{"grant_type" => "authorization_code"} = params),
    do: respond(conn, OAuth.exchange_code(params))

  def create(conn, %{"grant_type" => "refresh_token"} = params),
    do: respond(conn, OAuth.refresh(params))

  def create(conn, _params),
    do:
      respond(
        conn,
        {:error, "unsupported_grant_type", "Use authorization_code or refresh_token."}
      )

  defp respond(conn, result) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("pragma", "no-cache")

    case result do
      {:ok, tokens} ->
        json(conn, tokens)

      {:error, code, description} ->
        conn |> put_status(:bad_request) |> json(%{error: code, error_description: description})
    end
  end
end
