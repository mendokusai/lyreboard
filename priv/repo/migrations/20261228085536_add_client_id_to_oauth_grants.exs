defmodule Lyreboard.Repo.Migrations.AddClientIdToOauthGrants do
  use Ecto.Migration

  def change do
    alter table(:oauth_grants) do
      # the app a grant (and its refresh tokens) was issued to
      add :client_id, :text
    end
  end
end
