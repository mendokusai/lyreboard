defmodule Lyreboard.Repo.Migrations.CreateSessions do
  use Ecto.Migration

  def change do
    # Signed-in sessions, so signing out revokes the cookie and its socket
    # tokens everywhere (a copied cookie stops working).
    create table(:sessions, primary_key: false) do
      add :id, :string, primary_key: true
      add :space, :string, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:sessions, [:space])
  end
end
