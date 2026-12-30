defmodule Lyreboard.Repo.Migrations.AddSpaceToNotes do
  use Ecto.Migration

  def change do
    alter table(:notes) do
      # Whose note this is: "owner", or "demo:<visitor id>" (see Lyreboard.Space).
      # Existing notes are the owner's.
      add :space, :string, null: false, default: "owner"
    end

    create index(:notes, [:space, :updated_at])
  end
end
