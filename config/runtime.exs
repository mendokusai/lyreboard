import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/lyreboard start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :lyreboard, LyreboardWeb.Endpoint, server: true
end

# Companion LLM access. On a Sprite: the Claude connector gateway
# (LYRE_ANT_BASE_URL, placeholder key LYRE_ANT_API_KEY). In dev: Anthropic
# directly with the owner's key (LYREBOARD_ANT_API_KEY in ~/.zshrc).
case config_env() do
  :prod ->
    config :lyreboard, Lyreboard.Companion.Anthropic,
      base_url: System.get_env("LYRE_ANT_BASE_URL"),
      api_key: System.get_env("LYRE_ANT_API_KEY")

  :dev ->
    config :lyreboard, Lyreboard.Companion.Anthropic,
      base_url: "https://api.anthropic.com",
      api_key: System.get_env("LYREBOARD_ANT_API_KEY")

  :test ->
    :ok
end

# Local development: load values the setup wizards wrote to .env (gitignored),
# without overriding anything already set in the environment.
if config_env() == :dev and File.exists?(".env") do
  for line <- File.stream!(".env"),
      [_, key, value] <- [Regex.run(~r/^([A-Z_][A-Z0-9_]*)='(.*)'\s*$/, line)],
      System.get_env(key) == nil,
      # the wizard writes a ' inside a value as '\''
      do: System.put_env(key, String.replace(value, "'\\''", "'"))
end

# WorkOS AuthKit for the owner's sign-in. Missing values mean nobody can sign
# in as the owner (fails closed).
if config_env() in [:dev, :prod] do
  config :lyreboard, Lyreboard.WorkOS,
    client_id: System.get_env("WORKOS_CLIENT_ID"),
    api_key: System.get_env("WORKOS_API_KEY"),
    owner_emails: String.split(System.get_env("LYREBOARD_OWNER_EMAILS") || "", ",", trim: true)
end

# A sign-in shortcut for the e2e suite and local development. Never in
# production, whatever the environment says.
if config_env() != :prod and System.get_env("LYREBOARD_DEV_LOGIN") == "1" do
  config :lyreboard, :dev_login, true
end

holiday = System.get_env("LYREBOARD_HOLIDAY")

if holiday in ["on", "off"] do
  config :lyreboard, :holiday, String.to_existing_atom(holiday)
end

# e2e and CI: a deterministic fake instead of Claude (never in production).
if System.get_env("LYREBOARD_FAKE_COMPANION") && config_env() != :prod do
  config :lyreboard, :providers, anthropic: Lyreboard.Companion.FakeProvider
  config :lyreboard, Lyreboard.Companion.Deepgram, fake: true
end

# Voice notes: the Deepgram connector gateway (LYRE_DEEPGRAM_BASE_URL, no key:
# the connector holds it). Unset, voice notes say they aren't set up.
if config_env() != :test and System.get_env("LYRE_DEEPGRAM_BASE_URL") do
  config :lyreboard, Lyreboard.Companion.Deepgram,
    base_url: System.get_env("LYRE_DEEPGRAM_BASE_URL")
end

if config_env() == :prod do
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise """
      environment variable DATABASE_PATH is missing.
      For example: /etc/lyreboard/lyreboard.db
      """

  config :lyreboard,
         :uploads_dir,
         System.get_env("UPLOADS_DIR") || Path.join(Path.dirname(database_path), "uploads")

  config :lyreboard, Lyreboard.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :lyreboard, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :lyreboard, LyreboardWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :lyreboard, LyreboardWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :lyreboard, LyreboardWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
