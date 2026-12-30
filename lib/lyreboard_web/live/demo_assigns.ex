defmodule LyreboardWeb.DemoAssigns do
  @moduledoc "The demo banner's count and the 'features reduced' banner, kept current as agents spend."
  import Phoenix.Component, only: [assign: 3]

  alias Lyreboard.{Budget, Space}

  def assign_demo_left(socket) do
    space = socket.assigns.space
    left = if Space.demo?(space), do: Budget.remaining(space).research

    socket
    |> assign(:demo_left, left)
    # what's resting right now, for the "features reduced" banner
    |> assign(:reduced, Budget.resting(space))
  end
end
