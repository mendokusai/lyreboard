defmodule LyreboardWeb.AuthController do
  @moduledoc """
  The owner's sign-in through WorkOS AuthKit. A random `state` is kept in the
  session and must come back unchanged (no forged callbacks). Only the
  owner's email signs in as the owner; anyone else is turned away.
  """
  use LyreboardWeb, :controller
  require Logger

  alias Lyreboard.{Space, WorkOS}
  alias LyreboardWeb.Access

  def sign_in(conn, _params) do
    if WorkOS.configured?() do
      state = 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

      conn
      |> put_session(:oauth_state, state)
      |> redirect(external: WorkOS.authorize_url(url(~p"/auth/callback"), state))
    else
      conn
      |> put_flash(:error, "Sign-in isn't set up on this server yet.")
      |> redirect(to: ~p"/welcome")
    end
  end

  def callback(conn, %{"code" => code, "state" => state})
      when is_binary(code) and is_binary(state) do
    expected = get_session(conn, :oauth_state)
    conn = delete_session(conn, :oauth_state)

    with :ok <- check_state(expected, state),
         {:ok, %{email: email}} <- WorkOS.authenticate(code),
         true <- WorkOS.owner?(email) do
      conn = Access.sign_in(conn, Space.owner())
      {back, conn} = LyreboardWeb.OAuthAuthorizeController.return_path(conn)
      redirect(conn, to: back || ~p"/")
    else
      false -> turn_away(conn, "That account isn't the owner of this Lyreboard.")
      {:error, :bad_state} -> turn_away(conn, "Sign-in didn't complete. Try again?")
      {:error, reason} -> fail(conn, reason)
    end
  end

  def callback(conn, _params), do: turn_away(conn, "Sign-in didn't complete. Try again?")

  defp check_state(expected, state) when is_binary(expected) do
    if Plug.Crypto.secure_compare(expected, state), do: :ok, else: {:error, :bad_state}
  end

  defp check_state(_expected, _state), do: {:error, :bad_state}

  defp turn_away(conn, message) do
    conn |> put_flash(:error, message) |> redirect(to: ~p"/welcome")
  end

  defp fail(conn, reason) do
    Logger.warning("WorkOS sign-in failed: #{inspect(reason)}")
    turn_away(conn, "Sign-in didn't complete. Try again?")
  end
end
