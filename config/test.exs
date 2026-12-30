import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :lyreboard, Lyreboard.Repo,
  database: Path.expand("../lyreboard_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :lyreboard, LyreboardWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "cemXhulB6zj+1gejMdCDi3dPU8a0PKIU4KB0ZMVga6yQynYWbXzx2mv5h/4kT8c4",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Companion: agents call the mock provider; the Anthropic adapter's own tests
# run against a Req.Test stub. No network, no tokens.
config :lyreboard, :providers, anthropic: Lyreboard.Companion.ProviderMock

config :lyreboard, Lyreboard.Companion.Anthropic,
  base_url: "https://api.anthropic.test",
  api_key: "test",
  req_options: [plug: {Req.Test, Lyreboard.Companion.Anthropic}]

# Voice notes: Deepgram is a Req.Test stub.
config :lyreboard, Lyreboard.Companion.Deepgram,
  base_url: "https://deepgram.test",
  req_options: [plug: {Req.Test, Lyreboard.Companion.Deepgram}]

# WorkOS AuthKit: a fake application and owner; the API is a Req.Test stub.
config :lyreboard, Lyreboard.WorkOS,
  client_id: "client_test",
  api_key: "sk_test_secret",
  owner_emails: ["owner@example.com"],
  req_options: [plug: {Req.Test, Lyreboard.WorkOS}]

# The demo sandbox sweeper runs on a timer; tests call Demo.sweep/0 directly.
config :lyreboard, :demo_sweeper, false

config :lyreboard, :uploads_dir, Path.join(System.tmp_dir!(), "lyreboard-test-uploads")
