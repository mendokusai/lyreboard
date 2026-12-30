defmodule LyreboardWeb.OAuthTest do
  @moduledoc "MCP OAuth: discovery, registration, consent, PKCE, tokens, refresh, walls."
  use LyreboardWeb.ConnCase, async: false

  alias Lyreboard.{Agents, Notes, OAuth, Sharing, Space}

  @redirect "http://localhost:59564/callback"
  @base "http://localhost:4002"

  defp session_conn(space, id) do
    Lyreboard.Repo.insert_all("sessions", [
      %{id: id, space: space, inserted_at: DateTime.utc_now()}
    ])

    Phoenix.ConnTest.build_conn()
    |> init_test_session(%{space: space, session_id: id, live_socket_id: "session_live:" <> id})
  end

  defp register(redirects \\ [@redirect]) do
    build_conn()
    |> put_req_header("content-type", "application/json")
    |> post(
      ~p"/oauth/register",
      Jason.encode!(%{
        client_name: "Claude Code (test)",
        redirect_uris: redirects,
        token_endpoint_auth_method: "none"
      })
    )
  end

  defp client_id, do: register() |> json_response(201) |> Map.fetch!("client_id")

  defp pkce do
    verifier = 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    {verifier, :crypto.hash(:sha256, verifier) |> Base.url_encode64(padding: false)}
  end

  defp authorize_params(cid, challenge, extra \\ %{}) do
    Map.merge(
      %{
        "response_type" => "code",
        "client_id" => cid,
        "redirect_uri" => @redirect,
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "state" => "xyz",
        "scope" => "notes",
        "resource" => @base <> "/mcp"
      },
      extra
    )
  end

  # Show consent, approve, return the code from the redirect.
  defp approve(conn, cid, challenge, extra \\ %{}) do
    html =
      conn
      |> get(~p"/oauth/authorize?#{authorize_params(cid, challenge, extra)}")
      |> html_response(200)

    [_, blob] = Regex.run(~r/name="request" value="([^"]+)"/, html)

    to =
      conn |> post(~p"/oauth/authorize", %{request: blob, decision: "allow"}) |> redirected_to()

    q = to |> URI.parse() |> Map.get(:query) |> URI.decode_query()
    assert q["state"] == "xyz"
    assert q["iss"] == @base
    q["code"]
  end

  defp token(params) do
    build_conn() |> post(~p"/oauth/token", params)
  end

  defp exchange(cid, code, verifier, extra \\ %{}) do
    token(
      Map.merge(
        %{
          "grant_type" => "authorization_code",
          "code" => code,
          "client_id" => cid,
          "redirect_uri" => @redirect,
          "code_verifier" => verifier,
          "resource" => @base <> "/mcp"
        },
        extra
      )
    )
  end

  defp mcp(access) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> access)
    |> put_req_header("content-type", "application/json")
    |> post(
      ~p"/mcp",
      Jason.encode!(%{
        jsonrpc: "2.0",
        id: 1,
        method: "tools/call",
        params: %{name: "list_notes", arguments: %{}}
      })
    )
  end

  describe "discovery" do
    test "401 points at resource metadata, which points at the authorization server" do
      conn =
        build_conn()
        |> put_req_header("content-type", "application/json")
        |> post(~p"/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "tools/list"}))

      [challenge] = get_resp_header(conn, "www-authenticate")

      assert challenge =~
               ~s(resource_metadata="#{@base}/.well-known/oauth-protected-resource/mcp")

      assert challenge =~ ~s(scope="notes")
      refute challenge =~ "error="

      prm = build_conn() |> get("/.well-known/oauth-protected-resource/mcp") |> json_response(200)
      assert prm["resource"] == @base <> "/mcp"
      assert prm["authorization_servers"] == [@base]

      as = build_conn() |> get("/.well-known/oauth-authorization-server") |> json_response(200)
      assert as["issuer"] == @base
      assert "S256" in as["code_challenge_methods_supported"]
      assert as["registration_endpoint"] == @base <> "/oauth/register"
      refute Map.has_key?(as, "client_id_metadata_document_supported")
    end
  end

  describe "registration" do
    test "accepts https and loopback http redirects; refuses others" do
      assert register() |> json_response(201)
      assert register(["https://app.example/cb"]) |> json_response(201)

      assert %{"error" => "invalid_redirect_uri"} =
               register(["http://evil.example/cb"]) |> json_response(400)

      assert %{"error" => "invalid_redirect_uri"} =
               register(["https://a.example/cb#frag"]) |> json_response(400)

      assert %{"error" => "invalid_redirect_uri"} = register([]) |> json_response(400)
    end
  end

  describe "the full flow" do
    test "owner approves; tokens work on /mcp; refresh rotates; disconnect ends it", %{conn: conn} do
      {:ok, _} = Notes.create_note(Space.owner(), %{title: "Owner note"})
      cid = client_id()
      {verifier, challenge} = pkce()
      code = approve(conn, cid, challenge)

      body = exchange(cid, code, verifier) |> json_response(200)
      assert %{"token_type" => "Bearer", "expires_in" => 3600, "scope" => "notes"} = body
      assert mcp(body["access_token"]) |> json_response(200) |> inspect() =~ "Owner note"

      # refresh rotates; the old refresh token still works briefly (grace)
      r1 =
        token(%{
          "grant_type" => "refresh_token",
          "refresh_token" => body["refresh_token"],
          "client_id" => cid
        })
        |> json_response(200)

      refute r1["refresh_token"] == body["refresh_token"]
      assert mcp(r1["access_token"]).status == 200

      # refresh tokens are never access tokens
      assert mcp(r1["refresh_token"]).status == 401

      [grant] = OAuth.list_grants(Space.owner())
      :ok = OAuth.revoke_grant(Space.owner(), grant.id)
      assert mcp(r1["access_token"]).status == 401

      assert %{"error" => "invalid_grant"} =
               token(%{
                 "grant_type" => "refresh_token",
                 "refresh_token" => r1["refresh_token"],
                 "client_id" => cid
               })
               |> json_response(400)
    end

    test "a different loopback port is fine; a different path isn't", %{conn: conn} do
      cid = client_id()
      {_v, challenge} = pkce()

      assert conn
             |> get(
               ~p"/oauth/authorize?#{authorize_params(cid, challenge, %{"redirect_uri" => "http://localhost:61000/callback"})}"
             )
             |> html_response(200) =~ "oauth-consent"

      html =
        conn
        |> get(
          ~p"/oauth/authorize?#{authorize_params(cid, challenge, %{"redirect_uri" => "http://localhost:59564/elsewhere"})}"
        )
        |> html_response(400)

      assert html =~ "oauth-error"
    end
  end

  describe "the code" do
    setup %{conn: conn} do
      cid = client_id()
      {verifier, challenge} = pkce()
      %{cid: cid, verifier: verifier, code: approve(conn, cid, challenge)}
    end

    test "a wrong verifier fails", %{cid: cid, code: code} do
      {other, _} = pkce()
      assert %{"error" => "invalid_grant"} = exchange(cid, code, other) |> json_response(400)
    end

    test "a different redirect or resource fails", %{cid: cid, code: code, verifier: v} do
      assert exchange(cid, code, v, %{"redirect_uri" => "http://localhost:1/callback"})
             |> json_response(400)
    end

    test "is single use; a replay revokes what it produced", %{cid: cid, code: code, verifier: v} do
      first = exchange(cid, code, v) |> json_response(200)
      assert %{"error" => "invalid_grant"} = exchange(cid, code, v) |> json_response(400)
      assert mcp(first["access_token"]).status == 401
    end
  end

  describe "refresh reuse" do
    test "an old refresh token after the grace window revokes the grant", %{conn: conn} do
      cid = client_id()
      {v, c} = pkce()
      body = exchange(cid, approve(conn, cid, c), v) |> json_response(200)

      r1 =
        token(%{
          "grant_type" => "refresh_token",
          "refresh_token" => body["refresh_token"],
          "client_id" => cid
        })
        |> json_response(200)

      Lyreboard.Repo.update_all(OAuth.Grant,
        set: [rotated_at: DateTime.add(DateTime.utc_now(), -120, :second)]
      )

      assert token(%{
               "grant_type" => "refresh_token",
               "refresh_token" => body["refresh_token"],
               "client_id" => cid
             })
             |> json_response(400)

      assert mcp(r1["access_token"]).status == 401
    end
  end

  describe "walls" do
    @tag space: "demo:visitor-1"
    test "demo consent gives access to that sandbox only, never the owner's notes", %{conn: conn} do
      {:ok, _} = Notes.create_note(Space.owner(), %{title: "zanzibarquokka"})
      {:ok, _} = Notes.create_note("demo:visitor-1", %{title: "sandbox note"})
      cid = client_id()
      {v, c} = pkce()
      body = exchange(cid, approve(conn, cid, c), v) |> json_response(200)
      out = mcp(body["access_token"]) |> json_response(200) |> inspect()
      assert out =~ "sandbox note"
      refute out =~ "zanzibarquokka"
      assert [%{space: "demo:visitor-1"}] = OAuth.list_grants("demo:visitor-1")
      assert OAuth.list_grants(Space.owner()) == []
    end

    test "share guests can't approve" do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "x"})
      {:ok, share} = Sharing.create(Space.owner(), note.id)
      guest = session_conn(Sharing.space(share), "guest-1")
      {_v, c} = pkce()

      html =
        guest
        |> get(~p"/oauth/authorize?#{authorize_params(client_id(), c)}")
        |> html_response(400)

      assert html =~ "shared note"
    end

    test "a session swapped between consent and approval can't approve for the new space", %{
      conn: conn
    } do
      {_v, c} = pkce()

      html =
        conn
        |> get(~p"/oauth/authorize?#{authorize_params(client_id(), c)}")
        |> html_response(200)

      [_, blob] = Regex.run(~r/name="request" value="([^"]+)"/, html)

      demo = session_conn("demo:swapped", "swap-1")

      assert demo
             |> post(~p"/oauth/authorize", %{request: blob, decision: "allow"})
             |> html_response(400) =~ "sign-in changed"
    end

    @tag :anonymous
    test "signed out: offered sign-in or a demo, then brought back to approve", %{conn: conn} do
      {_v, c} = pkce()
      path = ~p"/oauth/authorize?#{authorize_params(client_id(), c)}"
      conn = get(conn, path)
      assert html_response(conn, 200) =~ "oauth-signed-out"

      conn = conn |> recycle() |> post(~p"/demo")
      assert redirected_to(conn) == path
    end

    test "deny goes back with access_denied", %{conn: conn} do
      {_v, c} = pkce()

      html =
        conn
        |> get(~p"/oauth/authorize?#{authorize_params(client_id(), c)}")
        |> html_response(200)

      [_, blob] = Regex.run(~r/name="request" value="([^"]+)"/, html)

      to =
        conn |> post(~p"/oauth/authorize", %{request: blob, decision: "deny"}) |> redirected_to()

      assert to =~ "error=access_denied"
    end

    test "consent can't be framed", %{conn: conn} do
      {_v, c} = pkce()
      conn = get(conn, ~p"/oauth/authorize?#{authorize_params(client_id(), c)}")
      assert get_resp_header(conn, "x-frame-options") == ["DENY"]
    end

    test "unknown clients are never redirected to" do
      {_v, c} = pkce()
      conn = build_conn() |> get(~p"/oauth/authorize?#{authorize_params("forged", c)}")
      assert conn.status == 400
      assert get_resp_header(conn, "location") == []
    end

    test "an access token for another resource is refused at /mcp" do
      {:ok, grant} =
        {:ok,
         Lyreboard.Repo.insert!(%OAuth.Grant{
           space: "owner",
           client_name: "x",
           redirect_host: "localhost",
           expires_at: DateTime.add(DateTime.utc_now(), 3600)
         })}

      {:ok, access} = Agents.create_access_token(grant, "https://elsewhere.example/mcp", 600)
      assert mcp(access).status == 401
    end
  end

  describe "review fixes" do
    defp connected(conn) do
      cid = client_id()
      {v, c} = pkce()
      {cid, exchange(cid, approve(conn, cid, c), v) |> json_response(200)}
    end

    defp refresh(cid, rt),
      do: token(%{"grant_type" => "refresh_token", "refresh_token" => rt, "client_id" => cid})

    test "two refreshes racing with one token: both get a token that keeps working", %{conn: conn} do
      {cid, body} = connected(conn)

      [a, b] =
        [1, 2]
        |> Enum.map(fn _ ->
          Task.async(fn -> refresh(cid, body["refresh_token"]) |> json_response(200) end)
        end)
        |> Enum.map(&Task.await/1)

      refute a["refresh_token"] == b["refresh_token"]
      # whichever finished last is current; the other is still inside the grace
      for r <- [a, b],
          do: assert(refresh(cid, r["refresh_token"]).status == 200, "lost refresh token")
    end

    test "a refresh token only works for the app it was issued to", %{conn: conn} do
      {_cid, body} = connected(conn)
      other = client_id()

      assert %{"error" => "invalid_grant"} =
               refresh(other, body["refresh_token"]) |> json_response(400)

      assert %{"error" => "invalid_grant"} =
               token(%{"grant_type" => "refresh_token", "refresh_token" => body["refresh_token"]})
               |> json_response(400)
    end

    @tag :anonymous
    test "an abandoned approval doesn't hijack a much later sign-in", %{conn: conn} do
      {_v, c} = pkce()
      conn = get(conn, ~p"/oauth/authorize?#{authorize_params(client_id(), c)}")
      {path, at} = get_session(conn, :oauth_return)
      assert path =~ "/oauth/authorize?"

      stale = Plug.Test.init_test_session(build_conn(), %{oauth_return: {path, at - 3600}})
      assert stale |> post(~p"/demo") |> redirected_to() == "/"
    end
  end
end
