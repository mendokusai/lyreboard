defmodule Lyreboard.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias Lyreboard.Companion.Spellcheck

  @impl true
  def start(_type, _args) do
    :ok = Spellcheck.init_cache()

    children =
      [
        LyreboardWeb.Telemetry,
        Lyreboard.Repo,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:lyreboard, :ecto_repos), skip: skip_migrations?()},
        {DNSCluster, query: Application.get_env(:lyreboard, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Lyreboard.PubSub},
        {Registry, keys: :unique, name: Lyreboard.Collab.Registry},
        {DynamicSupervisor, name: Lyreboard.Collab.Supervisor, strategy: :one_for_one},
        Lyreboard.Companion.VocabularyServer,
        {Task.Supervisor, name: Lyreboard.Companion.TaskSupervisor},
        # Start a worker by calling: Lyreboard.Worker.start_link(arg)
        # {Lyreboard.Worker, arg},
        # Start to serve requests, typically the last entry
        LyreboardWeb.Endpoint
      ] ++ demo_sweeper()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Lyreboard.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Wipes stale demo sandboxes (off in tests).
  defp demo_sweeper do
    if Application.get_env(:lyreboard, :demo_sweeper, true),
      do: [{Lyreboard.Demo.Sweeper, []}],
      else: []
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    LyreboardWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations? do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
