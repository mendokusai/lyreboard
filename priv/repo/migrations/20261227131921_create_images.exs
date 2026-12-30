defmodule Lyreboard.Repo.Migrations.CreateImages do
  use Ecto.Migration

  def change do
    # Images in notes. The bytes live in the uploads directory (one file per
    # id); this row says whose they are.
    create table(:images, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :note_id, references(:notes, on_delete: :delete_all), null: false
      add :space, :string, null: false
      add :content_type, :string, null: false
      add :byte_size, :integer, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:images, [:note_id])
  end
end
