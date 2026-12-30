defmodule Lyreboard.Margin.ResearchTest do
  use ExUnit.Case, async: true

  import Mox
  alias Lyreboard.Companion.Agents.Research
  alias Lyreboard.Companion.ProviderMock

  setup :verify_on_exit!

  test "without citation markers, the searched pages become the sources" do
    expect(ProviderMock, :request, fn _, _ ->
      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [
           %{"type" => "server_tool_use", "id" => "s", "name" => "web_search", "input" => %{}},
           %{
             "type" => "web_search_tool_result",
             "content" => [
               %{
                 "type" => "web_search_result",
                 "url" => "https://sqlite.org/wal.html",
                 "title" => "Write-Ahead Logging"
               },
               %{
                 "type" => "web_search_result",
                 "url" => "https://sqlite.org/wal.html",
                 "title" => "dupe"
               },
               %{
                 "type" => "web_search_result",
                 "url" => "https://ex.org/nfs",
                 "title" => "NFS and SQLite"
               }
             ]
           },
           %{"type" => "text", "text" => "Generally no."}
         ]
       }}
    end)

    assert {:ok, %{answer: "Generally no.", sources: sources}} =
             Research.run("q", "", ["wal nfs"])

    assert sources == [
             %{"url" => "https://sqlite.org/wal.html", "title" => "Write-Ahead Logging"},
             %{"url" => "https://ex.org/nfs", "title" => "NFS and SQLite"}
           ]
  end

  test "pause_turn is continued until the answer arrives" do
    ProviderMock
    |> expect(:request, fn _, _ ->
      {:ok, %{"stop_reason" => "pause_turn", "content" => [%{"type" => "server_tool_use"}]}}
    end)
    |> expect(:request, fn req, _ ->
      assert %{role: "assistant"} = List.last(req.messages)
      {:ok, %{"stop_reason" => "end_turn", "content" => [%{"type" => "text", "text" => "done"}]}}
    end)

    assert {:ok, %{answer: "done"}} = Research.run("q", "", [])
  end
end
