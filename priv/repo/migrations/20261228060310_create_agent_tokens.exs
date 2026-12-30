defmodule Lyreboard.Repo.Migrations.CreateAgentTokens do
  use Ecto.Migration

  def change do
    # Tokens that let an agent (an MCP client) act in one space. Only a hash
    # of each token is stored.
    create table(:agent_tokens) do
      add :token_hash, :binary, null: false
      add :space, :string, null: false
      add :client_name, :string, null: false
      add :expires_at, :utc_datetime_usec, null: false
      add :revoked_at, :utc_datetime_usec
      add :last_used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:agent_tokens, [:token_hash])
    create index(:agent_tokens, [:space])
  end
end
