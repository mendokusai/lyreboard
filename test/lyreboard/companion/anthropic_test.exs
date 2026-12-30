defmodule Lyreboard.Companion.AnthropicTest do
  use ExUnit.Case, async: true

  alias Lyreboard.Companion.Anthropic

  @config [base_url: "https://gateway.example/v1/gateway/claude/conn", api_key: "sprites"]

  test "posts the request to <base>/v1/messages with auth and version headers" do
    Req.Test.stub(Anthropic, fn conn ->
      assert conn.method == "POST"
      assert conn.request_path == "/v1/gateway/claude/conn/v1/messages"
      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["sprites"]
      assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      assert %{"model" => "claude-haiku-5-5"} = Jason.decode!(body)

      Req.Test.json(conn, %{
        "type" => "message",
        "content" => [%{"type" => "text", "text" => "hi"}]
      })
    end)

    assert {:ok, %{"content" => [%{"text" => "hi"}]}} =
             Anthropic.request(
               %{model: "claude-haiku-5-5", max_tokens: 10, messages: []},
               @config
             )
  end

  test "a base URL that already ends in /v1 (the Anthropic connector's form) is not doubled" do
    Req.Test.stub(Anthropic, fn conn ->
      assert conn.request_path == "/v1/gateway/anthropic/conn/v1/messages"
      Req.Test.json(conn, %{"content" => []})
    end)

    assert {:ok, _} =
             Anthropic.request(%{model: "m", messages: []},
               base_url: "https://gateway.example/v1/gateway/anthropic/conn/v1/"
             )
  end

  test "sends beta headers when the request asks for them" do
    Req.Test.stub(Anthropic, fn conn ->
      assert Plug.Conn.get_req_header(conn, "anthropic-beta") == [
               "server-side-fallback-2026-07-01"
             ]

      {:ok, body, conn} = Plug.Conn.read_body(conn)
      refute Map.has_key?(Jason.decode!(body), "betas")
      Req.Test.json(conn, %{"content" => []})
    end)

    assert {:ok, _} =
             Anthropic.request(
               %{model: "m", betas: ["server-side-fallback-2026-07-01"], messages: []},
               @config
             )
  end

  test "API errors come back as {:error, {:api, status, error}}" do
    Req.Test.stub(Anthropic, fn conn ->
      conn
      |> Plug.Conn.put_status(429)
      |> Req.Test.json(%{
        "type" => "error",
        "error" => %{"type" => "rate_limit_error", "message" => "slow down"}
      })
    end)

    assert {:error, {:api, 429, %{"type" => "rate_limit_error"}}} =
             Anthropic.request(%{model: "m", messages: []}, Keyword.put(@config, :retry, false))
  end

  test "a missing key is a clear configuration error, not a crash" do
    assert {:error, :not_configured} =
             Anthropic.request(%{model: "m", messages: []}, base_url: "x", api_key: nil)
  end
end
