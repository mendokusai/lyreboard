defmodule Lyreboard.Repo.Migrations.CreateNotes do
  use Ecto.Migration

  def change do
    create table(:notes) do
      add :title, :string, null: false, default: ""
      add :body, :text, null: false, default: ""

      timestamps(type: :utc_datetime_usec)
    end

    create index(:notes, [:updated_at])
  end
end
