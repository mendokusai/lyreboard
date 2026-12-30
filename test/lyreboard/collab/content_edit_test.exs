defmodule Lyreboard.Collab.ContentEditTest do
  use ExUnit.Case, async: true

  alias Lyreboard.Collab.Content
  alias Yex.Doc

  defp doc(body) do
    d = Doc.new()
    :ok = Content.seed(d, body)
    d
  end

  test "replace_text swaps the first occurrence, keeping other text (accents and emoji too)" do
    d = doc("Café at noon 🎉 sharp\nnoon again")
    assert :ok = Content.replace_text(d, "noon", "one")
    assert Content.to_text(d) == "Café at one 🎉 sharp\nnoon again"
    assert :ok = Content.replace_text(d, "🎉 sharp", "✅ ok")
    assert Content.to_text(d) == "Café at one ✅ ok\nnoon again"
  end

  test "replace_text reports when there's nothing to replace" do
    assert {:error, :not_found} = Content.replace_text(doc("hello"), "bye", "x")
  end

  test "append_finding adds a labelled, foldable block" do
    d = doc("text")
    :ok = Content.append_finding(d, "Agent · Claude Code", "line one\nline two")
    assert Content.to_text(d) == "text\nline one\nline two"
  end
end
