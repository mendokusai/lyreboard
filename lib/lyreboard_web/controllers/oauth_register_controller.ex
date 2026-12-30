defmodule LyreboardWeb.OAuthRegisterController do
  @moduledoc "RFC 7591 dynamic client registration (public clients only)."
  use LyreboardWeb, :controller

  alias Lyreboard.OAuth.Clients

  def create(conn, params) do
    case Clients.register(params) do
      {:ok, client_id, client} ->
        conn
        |> put_status(:created)
        |> put_resp_header("cache-control", "no-store")
        |> json(%{
          client_id: client_id,
          client_id_issued_at: System.system_time(:second),
          client_name: client.name,
          redirect_uris: client.redirect_uris,
          grant_types: ["authorization_code", "refresh_token"],
          response_types: ["code"],
          token_endpoint_auth_method: "none"
        })

      {:error, code, description} ->
        conn |> put_status(:bad_request) |> json(%{error: code, error_description: description})
    end
  end
end
