defmodule Lyreboard.Repo.Migrations.CreateOauthGrants do
  use Ecto.Migration

  def change do
    # An agent a user connected through OAuth (consent in the browser). Its
    # access tokens (agent_tokens.grant_id) are short-lived; its refresh
    # token is rotated on use. The grant itself ends at expires_at.
    create table(:oauth_grants) do
      add :space, :string, null: false
      add :client_name, :string, null: false
      add :redirect_host, :string, null: false
      add :refresh_hash, :binary
      # the previous refresh token, accepted briefly after a rotation
      add :prev_refresh_hash, :binary
      add :rotated_at, :utc_datetime_usec
      add :expires_at, :utc_datetime_usec, null: false
      add :revoked_at, :utc_datetime_usec
      add :last_used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:oauth_grants, [:refresh_hash])
    create index(:oauth_grants, [:space])

    # Authorization codes: single use, short-lived, bound to the request.
    create table(:oauth_codes) do
      add :code_hash, :binary, null: false
      add :client_id, :text, null: false
      add :space, :string, null: false
      add :redirect_uri, :text, null: false
      add :code_challenge, :string, null: false
      add :resource, :string, null: false
      add :expires_at, :utc_datetime_usec, null: false
      add :used_at, :utc_datetime_usec
      add :grant_id, references(:oauth_grants, on_delete: :delete_all)
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:oauth_codes, [:code_hash])

    alter table(:agent_tokens) do
      add :grant_id, references(:oauth_grants, on_delete: :delete_all)
      # the MCP server URL the token is for (nil: a pasted personal token)
      add :resource, :string
    end
  end
end
