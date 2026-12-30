defmodule Lyreboard.Demo.Sweeper do
  @moduledoc "Wipes stale demo sandboxes every hour."
  use GenServer
  require Logger

  @every :timer.hours(1)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    Process.send_after(self(), :sweep, :timer.minutes(1))
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    case Lyreboard.Demo.sweep() do
      0 -> :ok
      n -> Logger.info("demo sweep: wiped #{n} stale sandbox notes")
    end

    Process.send_after(self(), :sweep, @every)
    {:noreply, state}
  end
end
