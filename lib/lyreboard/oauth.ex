defmodule Lyreboard.OAuth do
  @moduledoc """
  Lyreboard as an OAuth 2.1 authorization server for MCP clients (spec
  2025-11-25): dynamic client registration (`Lyreboard.OAuth.Clients`),
  authorization code + PKCE (S256 only), refresh token rotation, and access
  tokens bound to the MCP resource. A grant belongs to one space (the
  owner's, or a demo sandbox) and never outlives it.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Agents, Repo}
  alias Lyreboard.OAuth.Clients

  @code_ttl 300
  @access_ttl 3600
  @refresh_grace 60
  @max_grants 10

  defmodule Grant do
    @moduledoc false
    use Ecto.Schema

    schema "oauth_grants" do
      field :space, :string
      field :client_name, :string
      field :client_id, :string
      field :redirect_host, :string
      field :refresh_hash, :binary
      field :prev_refresh_hash, :binary
      field :rotated_at, :utc_datetime_usec
      field :expires_at, :utc_datetime_usec
      field :revoked_at, :utc_datetime_usec
      field :last_used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  defmodule Code do
    @moduledoc false
    use Ecto.Schema

    schema "oauth_codes" do
      field :code_hash, :binary
      field :client_id, :string
      field :space, :string
      field :redirect_uri, :string
      field :code_challenge, :string
      field :resource, :string
      field :expires_at, :utc_datetime_usec
      field :used_at, :utc_datetime_usec
      field :grant_id, :integer
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  @doc "The protected resource: this server's MCP endpoint."
  def resource, do: LyreboardWeb.Endpoint.url() <> "/mcp"
  def issuer, do: LyreboardWeb.Endpoint.url()

  # ── Authorization request ────────────────────────────────────────────────

  @doc """
  Check an authorization request. `{:error, :no_redirect, msg}` means the
  client or redirect URI can't be trusted, so show an error and never
  redirect; `{:error, :redirect, code, msg}` goes back to the client.
  """
  def validate_request(params) do
    with {:ok, client} <- Clients.fetch(params["client_id"]),
         redirect when is_binary(redirect) <- params["redirect_uri"],
         true <- Clients.redirect_allowed?(client, redirect) do
      check_params(params, client, redirect)
    else
      _ ->
        {:error, :no_redirect,
         "This connection request isn't valid (unknown app or redirect address)."}
    end
  end

  defp check_params(params, client, redirect) do
    cond do
      params["response_type"] != "code" ->
        {:error, :redirect, "unsupported_response_type", "Only response_type=code."}

      params["code_challenge_method"] != "S256" or blank?(params["code_challenge"]) ->
        {:error, :redirect, "invalid_request", "PKCE with S256 is required."}

      params["resource"] not in [nil, resource()] ->
        {:error, :redirect, "invalid_target", "This server's only resource is #{resource()}."}

      params["scope"] not in [nil, "", "notes"] ->
        {:error, :redirect, "invalid_scope", "The only scope is notes."}

      true ->
        {:ok,
         %{
           client_id: params["client_id"],
           client_name: client.name,
           redirect_uri: redirect,
           redirect_host: URI.parse(redirect).host,
           code_challenge: params["code_challenge"],
           state: params["state"]
         }}
    end
  end

  @doc "Issue an authorization code after consent."
  def create_code(request, space) do
    code = secret("lbc_")

    Repo.insert!(%Code{
      code_hash: hash(code),
      client_id: request.client_id,
      space: space,
      redirect_uri: request.redirect_uri,
      code_challenge: request.code_challenge,
      resource: resource(),
      expires_at: DateTime.add(now(), @code_ttl, :second)
    })

    code
  end

  # ── Token endpoint ───────────────────────────────────────────────────────

  @doc "Exchange a code for tokens (grant_type=authorization_code)."
  def exchange_code(params) do
    code_hash = hash(params["code"] || "")
    used_at = now()

    # Consume atomically: only one exchange can win.
    {won, _} =
      Repo.update_all(
        from(c in Code,
          where: c.code_hash == ^code_hash and is_nil(c.used_at) and c.expires_at > ^used_at
        ),
        set: [used_at: used_at]
      )

    exchange_result(won, Repo.get_by(Code, code_hash: code_hash), params)
  end

  defp exchange_result(1, code, params) do
    if valid_exchange?(code, params),
      do: issue_grant(code),
      else: {:error, "invalid_grant", "That code doesn't match this request."}
  end

  # A replayed code: revoke what it already produced.
  defp exchange_result(0, %Code{grant_id: grant_id}, _params) when is_integer(grant_id) do
    revoke_grant_by_id(grant_id)
    {:error, "invalid_grant", "That code was already used."}
  end

  defp exchange_result(_, _code, _params),
    do: {:error, "invalid_grant", "That code is invalid or expired."}

  defp valid_exchange?(code, params) do
    code.client_id == params["client_id"] and code.redirect_uri == params["redirect_uri"] and
      params["resource"] in [nil, code.resource] and
      pkce_ok?(code.code_challenge, params["code_verifier"])
  end

  defp pkce_ok?(challenge, verifier)
       when is_binary(verifier) and byte_size(verifier) in 43..128 do
    computed = :crypto.hash(:sha256, verifier) |> Base.url_encode64(padding: false)
    Plug.Crypto.secure_compare(computed, challenge)
  end

  defp pkce_ok?(_, _), do: false

  defp issue_grant(code) do
    {:ok, client} = Clients.fetch(code.client_id)

    if length(list_grants(code.space)) >= @max_grants do
      {:error, "access_denied", "Too many connected agents. Disconnect one on the Agents page."}
    else
      refresh = secret("lbr_")

      grant =
        Repo.insert!(%Grant{
          space: code.space,
          client_name: client.name,
          client_id: code.client_id,
          redirect_host: URI.parse(code.redirect_uri).host,
          refresh_hash: hash(refresh),
          expires_at: DateTime.add(now(), Agents.lifetime(code.space), :second)
        })

      Repo.update_all(from(c in Code, where: c.id == ^code.id), set: [grant_id: grant.id])
      {:ok, tokens(grant, refresh)}
    end
  end

  @doc "Refresh (grant_type=refresh_token): rotates the refresh token."
  def refresh(params, retry? \\ true) do
    h = hash(params["refresh_token"] || "")
    t = now()
    grant = live_grant(h, params["client_id"] || "", t)

    case grant && rotate(grant, t) do
      {:ok, refresh} ->
        {:ok, tokens(grant, refresh)}

      # Another refresh rotated it first; ours is now the previous token,
      # still inside the grace, so try once more.
      :raced when retry? ->
        refresh(params, false)

      _ ->
        # An old refresh token presented after its grace: treat as stolen.
        if g = Repo.one(from g in Grant, where: g.prev_refresh_hash == ^h),
          do: revoke_grant_by_id(g.id)

        {:error, "invalid_grant", "That refresh token is invalid or expired. Connect again."}
    end
  end

  # The live grant a refresh token belongs to: its current token, or the
  # previous one inside the grace window. Bound to the app it was issued to
  # (public clients, OAuth 2.1).
  defp live_grant(h, client_id, t) do
    grace = DateTime.add(t, -@refresh_grace, :second)

    Repo.one(
      from g in Grant,
        where:
          (g.refresh_hash == ^h or (g.prev_refresh_hash == ^h and g.rotated_at > ^grace)) and
            g.client_id == ^client_id and is_nil(g.revoked_at) and g.expires_at > ^t
    )
  end

  # Rotate only if nobody else has since the grant was read.
  defp rotate(grant, t) do
    refresh = secret("lbr_")

    {n, _} =
      Repo.update_all(
        from(g in Grant, where: g.id == ^grant.id and g.refresh_hash == ^grant.refresh_hash),
        set: [
          prev_refresh_hash: grant.refresh_hash,
          refresh_hash: hash(refresh),
          rotated_at: t,
          last_used_at: t
        ]
      )

    if n == 1, do: {:ok, refresh}, else: :raced
  end

  defp tokens(grant, refresh) do
    # Never past the grant's own end (a demo sandbox's day).
    ttl = min(@access_ttl, max(DateTime.diff(grant.expires_at, now()), 1))
    {:ok, access} = Agents.create_access_token(grant, resource(), ttl)

    %{
      access_token: access,
      token_type: "Bearer",
      expires_in: ttl,
      refresh_token: refresh,
      scope: "notes"
    }
  end

  # ── Grants (connected agents) ────────────────────────────────────────────

  @doc "A space's connected agents, newest first."
  def list_grants(space) do
    t = now()

    Repo.all(
      from g in Grant,
        where: g.space == ^space and is_nil(g.revoked_at) and g.expires_at > ^t,
        order_by: [desc: g.id]
    )
  end

  @doc "Disconnect an agent: its access and refresh tokens stop working."
  def revoke_grant(space, id) do
    Repo.update_all(from(g in Grant, where: g.id == ^id and g.space == ^space),
      set: [revoked_at: now()]
    )

    :ok
  end

  defp revoke_grant_by_id(id) do
    Repo.update_all(from(g in Grant, where: g.id == ^id), set: [revoked_at: now()])
    :ok
  end

  @doc "Forget everything for these spaces (demo sweep)."
  def delete_spaces(spaces) do
    Repo.delete_all(from c in Code, where: c.space in ^spaces)
    Repo.delete_all(from g in Grant, where: g.space in ^spaces)
    :ok
  end

  defp secret(prefix),
    do: prefix <> (32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false))

  defp hash(s), do: :crypto.hash(:sha256, s)
  defp now, do: DateTime.utc_now()
  defp blank?(s), do: not is_binary(s) or s == ""
end
