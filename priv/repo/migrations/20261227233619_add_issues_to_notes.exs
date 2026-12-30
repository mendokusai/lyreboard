defmodule Lyreboard.Repo.Migrations.AddIssuesToNotes do
  use Ecto.Migration

  def change do
    alter table(:notes) do
      # nil: a plain note. Otherwise an issue: "open", "doing" or "done".
      add :status, :string
      # The note's to-dos (from its checklists), saved with its content:
      # [%{"text" => ..., "done" => bool}], for the to-do list and agents.
      add :todos, :text, null: false, default: "[]"
    end
  end
end
