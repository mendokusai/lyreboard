defmodule LyreboardWeb.MCPTest do
  @moduledoc "The MCP endpoint (Streamable HTTP, 2025-11-25): protocol, tools, walls."
  use LyreboardWeb.ConnCase, async: false

  alias Lyreboard.{Agents, Collab, Issues, Notes, Space}

  @moduletag :anonymous

  setup do
    {:ok, owner_token, _} = Agents.create_token(Space.owner(), "Claude Code")
    {:ok, demo_token, _} = Agents.create_token(Space.demo("v1"), "Claude Code")
    %{owner: owner_token, demo: demo_token}
  end

  defp rpc(conn, token, method, params \\ %{}, id \\ 1) do
    conn
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("accept", "application/json, text/event-stream")
    |> put_req_header("content-type", "application/json")
    |> put_req_header("mcp-protocol-version", "2025-11-25")
    |> post(~p"/mcp", Jason.encode!(%{jsonrpc: "2.0", id: id, method: method, params: params}))
  end

  defp call(conn, token, tool, args) do
    %{"result" => result} =
      conn |> rpc(token, "tools/call", %{name: tool, arguments: args}) |> json_response(200)

    result
  end

  defp text(%{"content" => [%{"type" => "text", "text" => t} | _]}), do: t

  describe "protocol" do
    test "initialize negotiates the version and names the server", %{conn: conn, owner: t} do
      body =
        conn
        |> rpc(t, "initialize", %{
          protocolVersion: "2025-11-25",
          capabilities: %{},
          clientInfo: %{name: "test", version: "1"}
        })
        |> json_response(200)

      assert %{"jsonrpc" => "2.0", "id" => 1, "result" => r} = body
      assert r["protocolVersion"] == "2025-11-25"
      assert r["capabilities"]["tools"]
      assert r["serverInfo"]["name"] == "lyreboard"
      assert is_binary(r["instructions"])
    end

    test "an older client version we support is echoed; an unknown one gets our latest", %{
      conn: conn,
      owner: t
    } do
      v = fn requested ->
        conn
        |> rpc(t, "initialize", %{
          protocolVersion: requested,
          capabilities: %{},
          clientInfo: %{name: "x"}
        })
        |> json_response(200)
        |> get_in(["result", "protocolVersion"])
      end

      assert v.("2025-06-18") == "2025-06-18"
      assert v.("1999-01-01") == "2025-11-25"
    end

    test "notifications are accepted with 202 and no body", %{conn: conn, owner: t} do
      conn =
        conn
        |> put_req_header("authorization", "Bearer " <> t)
        |> put_req_header("content-type", "application/json")
        |> post(~p"/mcp", Jason.encode!(%{jsonrpc: "2.0", method: "notifications/initialized"}))

      assert conn.status == 202
      assert conn.resp_body == ""
    end

    test "unknown methods and tools are JSON-RPC errors", %{conn: conn, owner: t} do
      assert %{"error" => %{"code" => -32_601}} = conn |> rpc(t, "nope") |> json_response(200)

      assert %{"error" => %{"code" => -32_602}} =
               conn |> rpc(t, "tools/call", %{name: "nope", arguments: %{}}) |> json_response(200)
    end

    test "GET is not offered (no server-sent stream)", %{conn: conn, owner: t} do
      conn =
        conn
        |> put_req_header("authorization", "Bearer " <> t)
        |> put_req_header("accept", "text/event-stream")
        |> get(~p"/mcp")

      assert conn.status == 405
    end

    test "an unsupported MCP-Protocol-Version header is a 400", %{conn: conn, owner: t} do
      conn =
        conn
        |> put_req_header("authorization", "Bearer " <> t)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("mcp-protocol-version", "1999-01-01")
        |> post(~p"/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "tools/list"}))

      assert conn.status == 400
    end

    test "a foreign Origin is refused", %{conn: conn, owner: t} do
      conn =
        conn
        |> put_req_header("origin", "https://evil.example")
        |> rpc(t, "tools/list")

      assert conn.status == 403
    end
  end

  describe "auth" do
    test "a refused token: 401 says invalid_token (and points at OAuth discovery)", %{conn: conn} do
      conn =
        conn
        |> put_req_header("authorization", "Bearer lb_not_a_real_token")
        |> put_req_header("content-type", "application/json")
        |> post(~p"/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "tools/list"}))

      assert conn.status == 401
      [challenge] = get_resp_header(conn, "www-authenticate")
      assert challenge =~ ~s(error="invalid_token")
      assert challenge =~ "resource_metadata="
    end

    test "a revoked or made-up token is refused", %{conn: conn, owner: t} do
      assert conn |> rpc("lb_made_up", "tools/list") |> Map.get(:status) == 401
      {:ok, id} = Agents.authenticate(t) |> then(fn {:ok, ctx} -> {:ok, ctx.token_id} end)
      :ok = Agents.revoke(Space.owner(), id)
      assert conn |> rpc(t, "tools/list") |> Map.get(:status) == 401
    end

    test "share guests can't get tokens" do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "x"})
      {:ok, share} = Lyreboard.Sharing.create(Space.owner(), note.id)
      assert {:error, :not_allowed} = Agents.create_token(Lyreboard.Sharing.space(share), "x")
    end
  end

  describe "tools" do
    test "lists the tools with input schemas", %{conn: conn, owner: t} do
      %{"result" => %{"tools" => tools}} = conn |> rpc(t, "tools/list") |> json_response(200)
      names = Enum.map(tools, & &1["name"])

      for n <-
            ~w(search_notes list_notes read_note create_note append_to_note replace_in_note
                  delete_note restore_note list_issues set_issue_status list_todos add_todo complete_todo),
          do: assert(n in names)

      assert Enum.all?(tools, &(&1["inputSchema"]["type"] == "object"))
    end

    test "create, read, append (as a labelled agent block), search", %{conn: conn, owner: t} do
      r =
        call(conn, t, "create_note", %{
          "title" => "Share link bug",
          "body" => "Wraps on small phones."
        })

      assert %{"id" => id} = r["structuredContent"]

      r =
        call(conn, t, "append_to_note", %{
          "id" => id,
          "text" => "Cause: the panel has a fixed width."
        })

      refute r["isError"]
      {:ok, pid} = Collab.ensure_doc(id)
      :ok = Collab.flush(pid)
      assert Notes.get_note_internal(id).body =~ "fixed width"

      read = conn |> call(t, "read_note", %{"id" => id}) |> text()
      assert read =~ "Share link bug"
      assert read =~ "Wraps on small phones."
      assert read =~ "Agent · Claude Code"

      found = conn |> call(t, "search_notes", %{"query" => "wraps"}) |> text()
      assert found =~ "Share link bug"
    end

    test "search sees edits still in the save window", %{conn: conn, owner: t} do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "Fresh"})
      {:ok, pid} = Collab.ensure_doc(note.id)

      :ok =
        Collab.edit(pid, fn doc ->
          Yex.XmlFragment.push(
            Yex.Doc.get_xml_fragment(doc, "default"),
            Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from("just typed pademelon")])
          )
        end)

      # not flushed yet; the tool saves open notes before searching
      assert conn |> call(t, "search_notes", %{"query" => "pademelon"}) |> text() =~ "Fresh"
    end

    test "issues and to-dos through tools", %{conn: conn, owner: t} do
      %{"structuredContent" => %{"id" => id}} =
        call(conn, t, "create_note", %{"title" => "Login bug"})

      refute call(conn, t, "set_issue_status", %{"id" => id, "status" => "doing"})["isError"]
      refute call(conn, t, "add_todo", %{"note_id" => id, "text" => "repro it"})["isError"]
      assert conn |> call(t, "list_issues", %{}) |> text() =~ "Login bug"
      assert conn |> call(t, "list_todos", %{}) |> text() =~ "repro it"
      refute call(conn, t, "complete_todo", %{"note_id" => id, "index" => 0})["isError"]
      assert [%{"done" => true}] = Notes.get_note_internal(id).todos
    end

    test "replace_in_note edits text; delete is soft and restorable", %{conn: conn, owner: t} do
      %{"structuredContent" => %{"id" => id}} =
        call(conn, t, "create_note", %{"title" => "Plan", "body" => "Meet at noon."})

      refute call(conn, t, "replace_in_note", %{"id" => id, "find" => "noon", "replace" => "one"})[
               "isError"
             ]

      assert conn |> call(t, "read_note", %{"id" => id}) |> text() =~ "Meet at one."

      assert call(conn, t, "replace_in_note", %{"id" => id, "find" => "nowhere", "replace" => "x"})[
               "isError"
             ]

      refute call(conn, t, "delete_note", %{"id" => id})["isError"]
      assert Notes.list_notes(Space.owner()) == []
      assert [_] = Notes.list_deleted(Space.owner())
      refute call(conn, t, "restore_note", %{"id" => id})["isError"]
      assert [_] = Notes.list_notes(Space.owner())
    end

    test "walls: a demo token never reaches the owner's notes", %{conn: conn, demo: d} do
      {:ok, mine} = Notes.create_note(Space.owner(), %{title: "Private", body: "zanzibarquokka"})
      :ok = Issues.add_todo(Space.owner(), mine.id, "zanzibarquokka task")

      for {tool, args} <- [
            {"search_notes", %{"query" => "zanzibarquokka"}},
            {"list_notes", %{}},
            {"list_todos", %{}},
            {"list_issues", %{}}
          ] do
        refute conn |> call(d, tool, args) |> inspect() =~ "zanzibarquokka"
      end

      for {tool, args} <- [
            {"read_note", %{"id" => mine.id}},
            {"append_to_note", %{"id" => mine.id, "text" => "x"}},
            {"replace_in_note", %{"id" => mine.id, "find" => "zanzibarquokka", "replace" => "x"}},
            {"delete_note", %{"id" => mine.id}},
            {"set_issue_status", %{"id" => mine.id, "status" => "done"}},
            {"complete_todo", %{"note_id" => mine.id, "index" => 0}}
          ] do
        assert call(conn, d, tool, args)["isError"], "#{tool} should be refused"
      end

      assert Notes.get_note_internal(mine.id).body =~ "zanzibarquokka"
      assert Notes.get_note_internal(mine.id).deleted_at == nil
    end
  end
end
