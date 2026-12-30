defmodule LyreboardWeb.OAuthAuthorizeController do
  @moduledoc """
  The OAuth authorization endpoint: where a person approves (or refuses) an
  agent connecting to their notes. Always asks; never auto-approves.

  Signed out, it offers sign-in or a demo sandbox and comes back here
  afterwards. The validated request travels to the decision as a signed
  blob naming the space and session that were shown, so a session swapped
  in between can't approve for a different space.
  """
  use LyreboardWeb, :controller

  alias Lyreboard.{Agents, OAuth, Space}
  alias LyreboardWeb.Access

  @salt "oauth consent"
  # how long a signed-out visitor has to sign in and come back to approve
  @return_ttl 600

  plug :deny_framing

  def show(conn, params) do
    case OAuth.validate_request(params) do
      {:error, :no_redirect, message} ->
        render_error(conn, message)

      {:error, :redirect, code, message} ->
        back(conn, params["redirect_uri"], %{
          error: code,
          error_description: message,
          state: params["state"]
        })

      {:ok, request} ->
        case Access.signed_in(get_session(conn)) do
          {:ok, space, session} -> consent(conn, request, space, session)
          :error -> signed_out(conn)
        end
    end
  end

  def decide(conn, %{"request" => blob, "decision" => decision}) do
    with {:ok, %{"r" => request, "s" => shown_space, "i" => shown_session}} <-
           Phoenix.Token.verify(LyreboardWeb.Endpoint, @salt, blob, max_age: 600),
         {:ok, ^shown_space, ^shown_session} <- Access.signed_in(get_session(conn)),
         true <- Agents.allowed?(shown_space) do
      request = Map.new(request, fn {k, v} -> {String.to_existing_atom(k), v} end)

      if decision == "allow" do
        code = OAuth.create_code(request, shown_space)
        back(conn, request.redirect_uri, %{code: code, state: request.state})
      else
        back(conn, request.redirect_uri, %{error: "access_denied", state: request.state})
      end
    else
      _ ->
        render_error(
          conn,
          "Your sign-in changed or this page expired. Start connecting again from your agent."
        )
    end
  end

  def decide(conn, _params), do: render_error(conn, "That wasn't a valid approval.")

  defp consent(conn, request, space, session) do
    if Agents.allowed?(space) do
      blob =
        Phoenix.Token.sign(LyreboardWeb.Endpoint, @salt, %{
          "r" => Map.new(request, fn {k, v} -> {Atom.to_string(k), v} end),
          "s" => space,
          "i" => session
        })

      render(conn, :consent,
        request: request,
        blob: blob,
        demo?: Space.demo?(space),
        space: space
      )
    else
      render_error(conn, "Agents can't be connected from a shared note. Ask its owner.")
    end
  end

  # Remember where to come back to, then offer sign-in or a demo sandbox.
  defp signed_out(conn) do
    conn
    |> put_session(:oauth_return, {current_path(conn), System.system_time(:second)})
    |> render(:signed_out, space: nil)
  end

  defp back(conn, redirect_uri, params) do
    query =
      params
      |> Map.put(:iss, OAuth.issuer())
      |> Enum.reject(fn {_, v} -> is_nil(v) end)
      |> URI.encode_query()

    sep = if String.contains?(redirect_uri, "?"), do: "&", else: "?"
    redirect(conn, external: redirect_uri <> sep <> query)
  end

  defp render_error(conn, message) do
    conn |> put_status(:bad_request) |> render(:error, message: message, space: nil)
  end

  defp deny_framing(conn, _opts) do
    conn
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("content-security-policy", "frame-ancestors 'none'")
  end

  @doc "Where to go after signing in: back to an interrupted OAuth approval, if any."
  def return_path(conn) do
    # Only a fresh round trip: an approval abandoned earlier must not
    # surface after some later, unrelated sign-in.
    conn_without = delete_session(conn, :oauth_return)

    case get_session(conn, :oauth_return) do
      {"/oauth/authorize?" <> _ = path, at} when is_integer(at) ->
        if System.system_time(:second) - at < @return_ttl,
          do: {path, conn_without},
          else: {nil, conn_without}

      _ ->
        {nil, conn_without}
    end
  end
end
