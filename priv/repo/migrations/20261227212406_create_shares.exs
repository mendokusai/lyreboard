defmodule Lyreboard.Repo.Migrations.CreateShares do
  use Ecto.Migration

  def change do
    # Share links: anyone with the token can co-edit one note, without an
    # account, until it expires or sharing is stopped.
    create table(:shares) do
      add :note_id, references(:notes, on_delete: :delete_all), null: false
      add :token, :string, null: false
      add :expires_at, :utc_datetime_usec, null: false
      add :stopped_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:shares, [:token])
    create index(:shares, [:note_id])
  end
end
