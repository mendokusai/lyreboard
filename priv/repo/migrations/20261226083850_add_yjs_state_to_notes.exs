defmodule Lyreboard.Repo.Migrations.AddYjsStateToNotes do
  use Ecto.Migration

  def change do
    alter table(:notes) do
      # Collaborative document state (Yjs update v1). Null until first opened
      # in the collaborative editor; then `body` is derived from it.
      add :yjs_state, :binary
    end
  end
end
