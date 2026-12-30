defmodule Lyreboard.Margin.ThinkTest do
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.Companion.Agents.Think
  alias Lyreboard.Companion.ProviderMock
  alias Lyreboard.Notes

  setup :verify_on_exit!

  test "uses my other notes through tools before answering" do
    {:ok, other} =
      Notes.create_note("owner", %{
        title: "Fly deploy notes",
        body: "We enabled WAL on the sprite."
      })

    ProviderMock
    |> expect(:request, fn _req, _ ->
      {:ok,
       %{
         "stop_reason" => "tool_use",
         "content" => [
           %{
             "type" => "tool_use",
             "id" => "t1",
             "name" => "search_notes",
             "input" => %{"query" => "WAL"}
           }
         ]
       }}
    end)
    |> expect(:request, fn req, _ ->
      [_user, %{role: "assistant"}, %{role: "user", content: [result]}] = req.messages
      assert result.type == "tool_result"
      assert result.content =~ "Fly deploy notes"
      assert result.content =~ "#{other.id}"

      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [
           %{
             "type" => "text",
             "text" => ~s|{"answer":"You enabled WAL already (Fly deploy notes).","queries":[]}|
           }
         ]
       }}
    end)

    assert {:ok, %{answer: "You enabled WAL" <> _, queries: []}} =
             Think.run("should look into WAL", "", nil, nil, "owner")
  end

  test "on its last turn it must answer: tools are switched off" do
    tool_call =
      {:ok,
       %{
         "stop_reason" => "tool_use",
         "content" => [
           %{
             "type" => "tool_use",
             "id" => "t",
             "name" => "search_notes",
             "input" => %{"query" => "x"}
           }
         ]
       }}

    ProviderMock
    # 4 turns: 3 with tools, then it must answer
    |> expect(:request, 3, fn req, _ ->
      refute Map.has_key?(req, :tool_choice)
      tool_call
    end)
    |> expect(:request, fn req, _ ->
      assert req.tool_choice == %{type: "none"}

      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => ~s({"answer":"a","queries":[]})}]
       }}
    end)

    assert {:ok, %{answer: "a"}} = Think.run("x", "", nil, nil, "owner")
  end

  test "the tool loop is capped" do
    stub(ProviderMock, :request, fn _req, _ ->
      {:ok,
       %{
         "stop_reason" => "tool_use",
         "content" => [
           %{
             "type" => "tool_use",
             "id" => "t",
             "name" => "search_notes",
             "input" => %{"query" => "x"}
           }
         ]
       }}
    end)

    assert {:error, :too_many_turns} = Think.run("x", "", nil, nil, "owner")
  end
end
