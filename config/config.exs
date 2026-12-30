# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :lyreboard,
  ecto_repos: [Lyreboard.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configures the endpoint
config :lyreboard, LyreboardWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: LyreboardWeb.ErrorHTML, json: LyreboardWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Lyreboard.PubSub,
  live_view: [signing_salt: "3gRW8Ca8"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  lyreboard: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.7",
  lyreboard: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configures Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

# SQLite allows one writer at a time; wait for the lock instead of failing
# fast (the default 2s was hit on first boot when migrations ran).
config :lyreboard, Lyreboard.Repo, busy_timeout: 5_000

# Demo mode's daily agent budget (runs per day). The owner is exempt. Web
# research is the expensive one; noticing and spelling are cheap.
config :lyreboard, Lyreboard.Budget,
  global: %{
    notice: 1_500,
    spelling: 1_500,
    think: 150,
    research: 40,
    sandbox: 400,
    image: 300,
    mcp: 20_000,
    read_list: 200,
    describe: 300,
    voice: 300
  },
  per_visitor: %{
    notice: 80,
    spelling: 80,
    think: 10,
    research: 3,
    sandbox: 6,
    image: 15,
    mcp: 500,
    read_list: 10,
    describe: 15,
    voice: 20
  },
  # Daily dollar ceilings per task, across all visitors (measured costs; see
  # docs/costs.md). The owner has one whole-day seatbelt instead.
  dollars: %{
    notice: 0.50,
    spelling: 0.50,
    think: 2.00,
    research: 2.00,
    read_list: 1.00,
    describe: 0.50,
    voice: 0.50
  },
  owner_dollars: 5.00

# Where images in notes are stored (one file per image). Prod overrides this
# with UPLOADS_DIR in runtime config.
config :lyreboard, :uploads_dir, Path.expand("../uploads", __DIR__)

# Keep secrets out of request logs (OAuth codes and tokens, share tokens).
config :phoenix, :filter_parameters, [
  "password",
  "code",
  "code_verifier",
  "refresh_token",
  "token",
  "request"
]
