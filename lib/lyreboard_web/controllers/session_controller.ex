defmodule LyreboardWeb.SessionController do
  @moduledoc """
  Signing in and out. `dev_login` exists for the test suite and local
  development only: it is refused unless `config :lyreboard, :dev_login` is
  true, which runtime config never sets in production.
  """
  use LyreboardWeb, :controller

  alias Lyreboard.Space
  alias LyreboardWeb.Access

  def dev_login(conn, params) do
    space = params["space"] || Space.owner()

    if Application.get_env(:lyreboard, :dev_login, false) and Space.valid?(space) do
      conn = Access.sign_in(conn, space)
      {back, conn} = LyreboardWeb.OAuthAuthorizeController.return_path(conn)
      redirect(conn, to: back || ~p"/")
    else
      conn |> put_status(:not_found) |> text("Not found")
    end
  end

  @doc "A fresh socket token for a long-open editor (or 401 when signed out)."
  def socket_token(conn, _params) do
    case Access.signed_in(get_session(conn)) do
      {:ok, space, session} -> json(conn, %{token: Access.socket_token(conn, space, session)})
      :error -> conn |> put_status(:unauthorized) |> json(%{error: "signed_out"})
    end
  end

  def sign_out(conn, _params) do
    conn |> Access.sign_out() |> redirect(to: ~p"/welcome")
  end
end
