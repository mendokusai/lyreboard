defmodule Lyreboard.Repo.Migrations.AddDeletedAtToNotes do
  use Ecto.Migration

  def change do
    alter table(:notes) do
      # Deleted, but not forgotten: hidden everywhere, restorable.
      add :deleted_at, :utc_datetime_usec
    end
  end
end
