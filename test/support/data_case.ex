defmodule Lyreboard.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use Lyreboard.DataCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox
  alias Lyreboard.Companion.Spellcheck

  using do
    quote do
      alias Lyreboard.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Lyreboard.DataCase
    end
  end

  setup tags do
    Lyreboard.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid = Sandbox.start_owner!(Lyreboard.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
    # Runs before the sandbox stops (on_exit is LIFO): no document process may
    # outlive its test, or a reused note id would see the previous test's doc.
    on_exit(&stop_collab_docs/0)
    Spellcheck.clear()
  end

  defp stop_collab_docs do
    for {_, pid, _, _} <- DynamicSupervisor.which_children(Lyreboard.Collab.Supervisor) do
      DynamicSupervisor.terminate_child(Lyreboard.Collab.Supervisor, pid)
    end
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
