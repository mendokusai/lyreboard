defmodule Lyreboard.Repo.Migrations.CreateAgentUsage do
  use Ecto.Migration

  def change do
    # Demo budget: agent runs per day, for all visitors ("all") and per visitor
    # space. In SQLite (not memory) so a restart can't reset the cap.
    create table(:agent_usage) do
      add :day, :date, null: false
      add :scope, :string, null: false
      add :agent, :string, null: false
      add :count, :integer, null: false, default: 0
    end

    create unique_index(:agent_usage, [:day, :scope, :agent])
  end
end
