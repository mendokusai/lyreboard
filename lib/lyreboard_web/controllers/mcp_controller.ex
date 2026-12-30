defmodule LyreboardWeb.MCPController do
  @moduledoc """
  `/mcp`: the Streamable HTTP transport. POST carries one JSON-RPC message
  and gets a JSON response (202 for notifications). GET is not offered (no
  server-initiated stream), so it's 405. Requests need a Bearer token; a
  foreign Origin is refused (DNS-rebinding protection).
  """
  use LyreboardWeb, :controller

  alias Lyreboard.{Agents, MCP}

  plug :check_origin
  plug :check_protocol_version
  plug :authenticate

  def post(conn, params) do
    message = Map.drop(params, ["_json"]) |> then(&(params["_json"] || &1))

    case MCP.handle(message, conn.assigns.agent) do
      nil -> send_resp(conn, 202, "")
      response -> json(conn, response)
    end
  end

  def get(conn, _params) do
    conn |> put_resp_header("allow", "POST") |> send_resp(405, "")
  end

  # ── plugs ────────────────────────────────────────────────────────────────
  defp check_origin(conn, _opts) do
    case get_req_header(conn, "origin") do
      [] -> conn
      [origin] -> if same_origin?(origin), do: conn, else: conn |> send_resp(403, "") |> halt()
    end
  end

  defp same_origin?(origin) do
    %URI{host: host, port: port} = URI.parse(origin)
    url = LyreboardWeb.Endpoint.struct_url()
    host == url.host and port == url.port
  end

  defp check_protocol_version(conn, _opts) do
    case get_req_header(conn, "mcp-protocol-version") do
      [] ->
        conn

      [v] ->
        if v in MCP.supported_versions(), do: conn, else: conn |> send_resp(400, "") |> halt()
    end
  end

  defp authenticate(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         {:ok, agent} <- Agents.authenticate(String.trim(token)),
         # an OAuth token must have been issued for this server
         true <- agent.resource in [nil, Lyreboard.OAuth.resource()] do
      assign(conn, :agent, agent)
    else
      _ ->
        # Points OAuth clients at discovery (RFC 9728); error= only when a
        # token was presented and refused.
        metadata = LyreboardWeb.Endpoint.url() <> "/.well-known/oauth-protected-resource/mcp"
        sent? = get_req_header(conn, "authorization") != []
        error = if sent?, do: ~s(, error="invalid_token"), else: ""

        conn
        |> put_resp_header(
          "www-authenticate",
          ~s(Bearer resource_metadata="#{metadata}", scope="notes") <> error
        )
        |> send_resp(401, "")
        |> halt()
    end
  end
end
