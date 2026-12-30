defmodule LyreboardWeb.Router do
  use LyreboardWeb, :router

  # Pictures load only from here (a note can't carry a tracking pixel); in
  # production, browsers are also told to only ever use HTTPS.
  @browser_headers Map.merge(
                     %{"content-security-policy" => "img-src 'self' data: blob:"},
                     if(Application.compile_env(:lyreboard, :secure_cookies, false),
                       do: %{"strict-transport-security" => "max-age=31536000"},
                       else: %{}
                     )
                   )

  import LyreboardWeb.Access, only: [put_socket_token: 2]

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {LyreboardWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, @browser_headers
    plug :put_socket_token
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # MCP (agents): JSON-RPC over HTTP, Bearer tokens, no browser session.
  # (No :accepts: clients GET with Accept: text/event-stream and must see
  # 405, not 406; the controller only ever answers JSON.)
  pipeline :mcp do
  end

  # OAuth for MCP clients: discovery, registration and tokens are plain JSON
  # endpoints (no session, no CSRF); consent is a browser page.
  pipeline :oauth_api do
    plug :accepts, ["json"]
  end

  scope "/", LyreboardWeb do
    pipe_through :oauth_api

    get "/.well-known/oauth-protected-resource", OAuthMetadataController, :protected_resource
    get "/.well-known/oauth-protected-resource/mcp", OAuthMetadataController, :protected_resource
    get "/.well-known/oauth-authorization-server", OAuthMetadataController, :authorization_server
    post "/oauth/register", OAuthRegisterController, :create
    post "/oauth/token", OAuthTokenController, :create
  end

  scope "/", LyreboardWeb do
    pipe_through :mcp

    post "/mcp", MCPController, :post
    get "/mcp", MCPController, :get
  end

  scope "/", LyreboardWeb do
    pipe_through :browser

    live "/welcome", WelcomeLive, :index
    post "/demo", DemoController, :start
    # (not logged: the token is the link's secret)
    get "/s/:token", ShareController, :show, log: false
    post "/s/:token", ShareController, :accept, log: false
    get "/oauth/authorize", OAuthAuthorizeController, :show
    post "/oauth/authorize", OAuthAuthorizeController, :decide
    get "/auth/sign-in", AuthController, :sign_in
    get "/auth/callback", AuthController, :callback
    get "/dev/login", SessionController, :dev_login
    get "/auth/socket-token", SessionController, :socket_token
    post "/notes/:note_id/images", ImageController, :create
    post "/notes/:note_id/voice", VoiceController, :create
    get "/images/:id", ImageController, :show
    delete "/sign-out", SessionController, :sign_out

    # Everything with notes needs a space (owner or demo); none means /welcome.
    live_session :space, on_mount: [{LyreboardWeb.Access, :require_space}] do
      live "/", NoteLive.Index, :index
      live "/notes/:id", NoteLive.Edit, :edit
      live "/notes/:id/work", NoteLive.Work, :work
      live "/agents", AgentsLive, :index
      live "/usage", UsageLive, :index
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", LyreboardWeb do
  #   pipe_through :api
  # end
end
