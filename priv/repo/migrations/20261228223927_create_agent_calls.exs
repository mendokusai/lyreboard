defmodule Lyreboard.Repo.Migrations.CreateAgentCalls do
  use Ecto.Migration

  def change do
    # One row per model call: what it used and what it cost (list prices),
    # so costs are measured, not estimated, and caps can be in dollars.
    create table(:agent_calls) do
      add :agent, :string, null: false
      add :model, :string, null: false
      # owner | demo | guest | user (the kind of space, for caps and reports)
      add :scope, :string, null: false
      add :input_tokens, :integer, null: false, default: 0
      add :output_tokens, :integer, null: false, default: 0
      add :cache_read_tokens, :integer, null: false, default: 0
      add :cache_write_tokens, :integer, null: false, default: 0
      add :web_searches, :integer, null: false, default: 0
      add :cost_usd, :float, null: false, default: 0.0
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:agent_calls, [:inserted_at])
    create index(:agent_calls, [:agent, :scope, :inserted_at])
  end
end
