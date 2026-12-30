defmodule Lyreboard.Agents do
  @moduledoc """
  Agent access: tokens that let an MCP client (Claude Code, say) act in one
  space through `/mcp`. The owner and demo visitors can have them (a demo
  token lasts as long as its sandbox, a day); share guests can't. Only a
  SHA-256 hash of each token is stored; the token itself is shown once.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Repo, Space}

  @prefix "lb_"
  # Live tokens a space may hold at once (revoke one to make another).
  @max_live 10

  defmodule Token do
    @moduledoc false
    use Ecto.Schema

    schema "agent_tokens" do
      field :token_hash, :binary
      field :space, :string
      field :client_name, :string
      field :expires_at, :utc_datetime_usec
      field :revoked_at, :utc_datetime_usec
      field :last_used_at, :utc_datetime_usec
      # set for OAuth access tokens: the grant they belong to, and the
      # resource (MCP server URL) they were issued for
      field :grant_id, :integer
      field :resource, :string
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  @doc """
  May this space connect agents? The owner and demo visitors (for their
  sandbox); never share guests. Signed-up users will join here.
  """
  def allowed?(space), do: Space.owner?(space) or Space.demo?(space)

  @doc "How long a space's agent access may last: a demo sandbox's day, or 90 days."
  def lifetime(space), do: default_lifetime(space)

  @doc "Make a pasted (personal) token for a space. Returns the token itself (shown once) and its record."
  def create_token(space, client_name, opts \\ []) do
    cond do
      not allowed?(space) -> {:error, :not_allowed}
      length(list_tokens(space)) >= @max_live -> {:error, :too_many}
      true -> insert_token(space, client_name, opts)
    end
  end

  defp insert_token(space, client_name, opts) do
    secret = @prefix <> (32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false))
    lifetime = Keyword.get(opts, :lifetime, default_lifetime(space))

    token =
      Repo.insert!(%Token{
        token_hash: hash(secret),
        space: space,
        client_name: client_name |> to_string() |> String.slice(0, 80),
        expires_at: DateTime.add(DateTime.utc_now(), lifetime, :second)
      })

    {:ok, secret, token}
  end

  @doc "An OAuth access token for a grant, for `resource`, lasting `ttl` seconds."
  def create_access_token(grant, resource, ttl) do
    secret = @prefix <> (32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false))

    Repo.insert!(%Token{
      token_hash: hash(secret),
      space: grant.space,
      client_name: grant.client_name,
      grant_id: grant.id,
      resource: resource,
      expires_at: DateTime.add(DateTime.utc_now(), ttl, :second)
    })

    {:ok, secret}
  end

  @doc """
  Check a presented access token: the space and client it acts for, and the
  resource it was issued for (nil for pasted tokens). An OAuth token stops
  working the moment its grant is revoked or ends.
  """
  def authenticate(@prefix <> _ = secret) do
    now = DateTime.utc_now()

    case Repo.one(
           from t in Token,
             left_join: g in "oauth_grants",
             on: g.id == t.grant_id,
             where:
               t.token_hash == ^hash(secret) and is_nil(t.revoked_at) and t.expires_at > ^now and
                 (is_nil(t.grant_id) or (is_nil(g.revoked_at) and g.expires_at > ^now)),
             select: t
         ) do
      %Token{} = t ->
        Repo.update_all(from(x in Token, where: x.id == ^t.id), set: [last_used_at: now])
        {:ok, %{space: t.space, client_name: t.client_name, token_id: t.id, resource: t.resource}}

      nil ->
        :error
    end
  end

  def authenticate(_), do: :error

  @doc "A space's live pasted tokens, newest first (OAuth tokens are listed as grants)."
  def list_tokens(space) do
    now = DateTime.utc_now()

    Repo.all(
      from t in Token,
        where:
          t.space == ^space and is_nil(t.revoked_at) and t.expires_at > ^now and
            is_nil(t.grant_id),
        order_by: [desc: t.id]
    )
  end

  @doc "Revoke one of a space's tokens."
  def revoke(space, id) do
    {_, _} =
      Repo.update_all(from(t in Token, where: t.id == ^id and t.space == ^space),
        set: [revoked_at: DateTime.utc_now()]
      )

    :ok
  end

  defp default_lifetime(space), do: if(Space.demo?(space), do: 24 * 3600, else: 90 * 24 * 3600)
  defp hash(secret), do: :crypto.hash(:sha256, secret)
end
