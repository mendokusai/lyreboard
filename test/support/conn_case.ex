defmodule LyreboardWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use LyreboardWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint LyreboardWeb.Endpoint

      use LyreboardWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import LyreboardWeb.ConnCase
    end
  end

  # Signed in as the owner unless the test is tagged :anonymous, or asks for
  # a demo space with @tag space: "demo:…".
  setup tags do
    Lyreboard.DataCase.setup_sandbox(tags)
    conn = Phoenix.ConnTest.build_conn()

    unless tags[:anonymous] do
      Lyreboard.Repo.insert_all("sessions", [
        %{id: "test-session", space: tags[:space] || "owner", inserted_at: DateTime.utc_now()}
      ])
    end

    conn =
      if tags[:anonymous],
        do: conn,
        else:
          Phoenix.ConnTest.init_test_session(conn, %{
            space: tags[:space] || "owner",
            session_id: "test-session",
            live_socket_id: "session_live:test-session"
          })

    {:ok, conn: conn}
  end
end
