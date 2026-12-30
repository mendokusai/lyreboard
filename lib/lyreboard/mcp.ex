defmodule Lyreboard.MCP do
  @moduledoc """
  Lyreboard's MCP server: JSON-RPC 2.0 messages over Streamable HTTP
  (spec 2025-11-25), stateless. Every request carries a token that names one
  space; every tool acts only within it (`Lyreboard.MCP.Tools`).
  """
  alias Lyreboard.MCP.Tools

  @latest "2025-11-25"
  @supported ["2025-11-25", "2025-06-18", "2025-03-26"]

  def supported_versions, do: @supported

  @instructions """
  Lyreboard is the user's notebook. Notes can be issues (status open, doing
  or done) and hold to-dos (checklists). Read before you write. Text you add
  with append_to_note appears as a labelled block with your name, so the
  user can tell your writing from theirs. Deleting is soft: deleted notes can
  be restored.
  """

  @doc "Handle one JSON-RPC message. Returns a response map, or nil for a notification."
  def handle(%{"jsonrpc" => "2.0", "method" => method, "id" => id} = msg, ctx) do
    case dispatch(method, msg["params"] || %{}, ctx) do
      {:ok, result} -> %{jsonrpc: "2.0", id: id, result: result}
      {:error, code, message} -> %{jsonrpc: "2.0", id: id, error: %{code: code, message: message}}
    end
  end

  def handle(%{"jsonrpc" => "2.0", "method" => _notification}, _ctx), do: nil

  def handle(_other, _ctx),
    do: %{jsonrpc: "2.0", id: nil, error: %{code: -32_600, message: "Invalid request"}}

  defp dispatch("initialize", params, _ctx) do
    requested = params["protocolVersion"]

    {:ok,
     %{
       protocolVersion: if(requested in @supported, do: requested, else: @latest),
       capabilities: %{tools: %{listChanged: false}},
       serverInfo: %{name: "lyreboard", title: "Lyreboard", version: "0.1.0"},
       instructions: @instructions
     }}
  end

  defp dispatch("ping", _params, _ctx), do: {:ok, %{}}
  defp dispatch("tools/list", _params, _ctx), do: {:ok, %{tools: Tools.list()}}

  defp dispatch("tools/call", %{"name" => name} = params, ctx) do
    if Tools.known?(name),
      do: {:ok, Tools.call(ctx, name, params["arguments"] || %{})},
      else: {:error, -32_602, "Unknown tool: #{name}"}
  end

  defp dispatch(method, _params, _ctx), do: {:error, -32_601, "Method not found: #{method}"}
end
