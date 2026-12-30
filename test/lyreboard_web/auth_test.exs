defmodule LyreboardWeb.AuthTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.WorkOS

  @moduletag :anonymous

  defp stub_workos(email) do
    Req.Test.stub(WorkOS, fn conn ->
      assert conn.method == "POST"
      assert conn.request_path == "/user_management/authenticate"
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      params = Jason.decode!(body)
      assert params["grant_type"] == "authorization_code"
      assert params["code"] == "the-code"
      assert params["client_id"] == "client_test"
      assert params["client_secret"] == "sk_test_secret"

      Req.Test.json(conn, %{
        "user" => %{"id" => "user_1", "email" => email, "email_verified" => true}
      })
    end)
  end

  defp start_sign_in(conn) do
    conn = get(conn, ~p"/auth/sign-in")
    location = redirected_to(conn, 302)
    %URI{query: q} = URI.parse(location)
    {conn, location, URI.decode_query(q)}
  end

  test "sign-in sends you to AuthKit with a state to check on the way back", %{conn: conn} do
    {_conn, location, q} = start_sign_in(conn)
    assert location =~ "https://api.workos.com/user_management/authorize?"
    assert q["client_id"] == "client_test"
    assert q["provider"] == "authkit"
    assert q["response_type"] == "code"
    assert q["redirect_uri"] == "http://localhost:4002/auth/callback"
    assert byte_size(q["state"]) >= 32
  end

  test "the owner comes back signed in as the owner", %{conn: conn} do
    stub_workos("Owner@Example.com")
    {conn, _, %{"state" => state}} = start_sign_in(conn)
    conn = conn |> recycle() |> get(~p"/auth/callback?code=the-code&state=#{state}")
    assert redirected_to(conn) == "/"
    assert get_session(conn, :space) == "owner"
  end

  test "anyone else is turned away", %{conn: conn} do
    stub_workos("stranger@example.org")
    {conn, _, %{"state" => state}} = start_sign_in(conn)
    conn = conn |> recycle() |> get(~p"/auth/callback?code=the-code&state=#{state}")
    assert redirected_to(conn) == "/welcome"
    refute get_session(conn, :space) == "owner"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "isn't the owner"
  end

  test "an unverified email isn't the owner, even if it matches", %{conn: conn} do
    Req.Test.stub(WorkOS, fn conn ->
      Req.Test.json(conn, %{
        "user" => %{"id" => "user_1", "email" => "owner@example.com", "email_verified" => false}
      })
    end)

    {conn, _, %{"state" => state}} = start_sign_in(conn)
    conn = conn |> recycle() |> get(~p"/auth/callback?code=the-code&state=#{state}")
    refute get_session(conn, :space) == "owner"
  end

  test "a callback with the wrong state is refused (no code exchange)", %{conn: conn} do
    Req.Test.stub(WorkOS, fn _ -> flunk("must not exchange the code") end)
    {conn, _, _} = start_sign_in(conn)
    conn = conn |> recycle() |> get(~p"/auth/callback?code=the-code&state=forged")
    assert redirected_to(conn) == "/welcome"
    refute get_session(conn, :space)
    # not "you aren't the owner": the sign-in just didn't complete
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "didn't complete"
  end

  test "a callback with no sign-in in progress is refused", %{conn: conn} do
    Req.Test.stub(WorkOS, fn _ -> flunk("must not exchange the code") end)
    conn = get(conn, ~p"/auth/callback?code=the-code&state=anything")
    assert redirected_to(conn) == "/welcome"
  end

  test "WorkOS errors don't sign anyone in", %{conn: conn} do
    Req.Test.stub(WorkOS, fn conn ->
      conn |> Plug.Conn.put_status(400) |> Req.Test.json(%{"error" => "invalid_grant"})
    end)

    {conn, _, %{"state" => state}} = start_sign_in(conn)
    conn = conn |> recycle() |> get(~p"/auth/callback?code=the-code&state=#{state}")
    assert redirected_to(conn) == "/welcome"
    refute get_session(conn, :space)
  end

  test "without WorkOS configured, nobody can become the owner", %{conn: conn} do
    previous = Application.get_env(:lyreboard, WorkOS)
    Application.put_env(:lyreboard, WorkOS, Keyword.merge(previous, client_id: nil))
    on_exit(fn -> Application.put_env(:lyreboard, WorkOS, previous) end)

    conn = get(conn, ~p"/auth/sign-in")
    assert redirected_to(conn) == "/welcome"
    refute get_session(conn, :space)
  end

  test "the welcome page offers sign-in", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/welcome")
    assert has_element?(view, "#sign-in[href='/auth/sign-in']")
  end
end
