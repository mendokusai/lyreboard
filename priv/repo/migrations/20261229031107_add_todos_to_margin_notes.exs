defmodule Lyreboard.Repo.Migrations.AddTodosToMarginNotes do
  use Ecto.Migration

  def change do
    alter table(:margin_notes) do
      # to-dos a Q? answer offers (from a photographed list, say)
      add :todos, {:array, :string}, default: []
    end
  end
end
