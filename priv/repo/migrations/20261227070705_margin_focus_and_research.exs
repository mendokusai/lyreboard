defmodule Lyreboard.Repo.Migrations.MarginFocusAndResearch do
  use Ecto.Migration

  def up do
    alter table(:margin_notes) do
      # The text I selected when asking (nil for noticed lines and Q? lines).
      add :focus, :text
      # The web research answer, kept beside the thinking answer (`answer`).
      add :research, :text
    end

    # Lines the notice agent passed over were stored as "dismissed"; they are
    # "skipped" now, so dismissed means a decision I made.
    execute "UPDATE margin_notes SET status = 'skipped' WHERE status = 'dismissed' AND prompt IS NULL AND kind = 'notice'"

    # Research answers used to overwrite the thinking answer.
    execute "UPDATE margin_notes SET research = answer WHERE sources IS NOT NULL AND sources != '[]'"
  end

  def down do
    execute "UPDATE margin_notes SET status = 'dismissed' WHERE status = 'skipped'"

    alter table(:margin_notes) do
      remove :focus
      remove :research
    end
  end
end
