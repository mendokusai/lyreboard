defmodule Lyreboard.Repo.Migrations.CreateMarginNotes do
  use Ecto.Migration

  def change do
    # The margin agent's notes beside a line of a note. Kept out of the Yjs
    # document so they never touch the text, spelling or word count.
    create table(:margin_notes) do
      add :note_id, references(:notes, on_delete: :delete_all), null: false
      add :anchor, :text, null: false
      add :kind, :string, null: false
      add :status, :string, null: false
      add :prompt, :string
      add :todo, :string
      add :answer, :text
      add :queries, :text
      add :sources, :text
      add :error, :string

      timestamps(type: :utc_datetime_usec)
    end

    create index(:margin_notes, [:note_id])
  end
end
