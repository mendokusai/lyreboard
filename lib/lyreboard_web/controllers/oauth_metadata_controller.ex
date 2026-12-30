defmodule LyreboardWeb.OAuthMetadataController do
  @moduledoc """
  OAuth discovery for MCP clients: protected resource metadata (RFC 9728)
  and authorization server metadata (RFC 8414). Lyreboard is both.
  """
  use LyreboardWeb, :controller

  def protected_resource(conn, _params) do
    base = LyreboardWeb.Endpoint.url()

    json(conn, %{
      resource: base <> "/mcp",
      authorization_servers: [base],
      scopes_supported: ["notes"],
      bearer_methods_supported: ["header"],
      resource_name: "Lyreboard"
    })
  end

  def authorization_server(conn, _params) do
    base = LyreboardWeb.Endpoint.url()

    json(conn, %{
      issuer: base,
      authorization_endpoint: base <> "/oauth/authorize",
      token_endpoint: base <> "/oauth/token",
      registration_endpoint: base <> "/oauth/register",
      response_types_supported: ["code"],
      grant_types_supported: ["authorization_code", "refresh_token"],
      code_challenge_methods_supported: ["S256"],
      token_endpoint_auth_methods_supported: ["none"],
      scopes_supported: ["notes"],
      authorization_response_iss_parameter_supported: true
    })
  end
end
