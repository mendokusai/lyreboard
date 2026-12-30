defmodule Lyreboard.Repo do
  use Ecto.Repo,
    otp_app: :lyreboard,
    adapter: Ecto.Adapters.SQLite3
end
