defmodule LyreboardWeb.ChannelCase do
  @moduledoc "Test case for channel tests, with a sandboxed database."
  use ExUnit.CaseTemplate

  using do
    quote do
      import Phoenix.ChannelTest
      import LyreboardWeb.ChannelCase

      @endpoint LyreboardWeb.Endpoint
    end
  end

  setup tags do
    Lyreboard.DataCase.setup_sandbox(tags)
    :ok
  end
end
