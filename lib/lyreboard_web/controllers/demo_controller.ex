defmodule LyreboardWeb.DemoController do
  @moduledoc """
  "Try the demo" (a POST, so crawlers and link prefetchers can't create
  sandboxes): no account, a sandbox of your own, remembered by the signed
  session. Its budget counts per network address (`Lyreboard.Space.demo_for/2`),
  and creating sandboxes is itself limited per address and per day.
  """
  use LyreboardWeb, :controller

  alias Lyreboard.Budget.Message
  require Logger

  alias Lyreboard.{Budget, Demo, Space}
  alias LyreboardWeb.Access

  def start(conn, _params) do
    case Access.signed_in(get_session(conn)) do
      {:ok, _space, _session} -> redirect(conn, to: ~p"/")
      :error -> new_sandbox(conn)
    end
  end

  defp new_sandbox(conn) do
    random = 12 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    space = Space.demo_for(client_ip(conn), random)

    case Budget.spend(space, :sandbox) do
      :ok ->
        :ok = Demo.seed(space)
        conn = Access.sign_in(conn, space)
        {back, conn} = LyreboardWeb.OAuthAuthorizeController.return_path(conn)
        redirect(conn, to: back || ~p"/")

      {:error, :budget_exhausted} ->
        conn
        |> put_flash(:error, Message.for(space, :sandbox))
        |> redirect(to: ~p"/welcome")
    end
  end

  # Behind Fly's edge the visitor's address arrives in a header.
  defp client_ip(conn) do
    forwarded = conn |> get_req_header("fly-client-ip") |> List.last()
    xff = conn |> get_req_header("x-forwarded-for") |> List.last()

    {source, ip} =
      cond do
        is_binary(forwarded) and forwarded != "" ->
          {"fly-client-ip", forwarded}

        # the hop our edge added (the rightmost): the leftmost is whatever the client sent
        is_binary(xff) and xff != "" ->
          {"x-forwarded-for", xff |> String.split(",") |> List.last() |> String.trim()}

        true ->
          {"remote_ip", conn.remote_ip |> :inet.ntoa() |> to_string()}
      end

    # Which header supplied it (never the address itself).
    Logger.info("demo sandbox: client address from #{source}")
    ip
  end
end
