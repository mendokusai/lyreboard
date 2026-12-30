defmodule Lyreboard.PictureReadingTest do
  @moduledoc "Agents that see pictures: Read list, and Q? with the note's pictures."
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.Companion.Agents.ReadList
  alias Lyreboard.Companion.{Pictures, ProviderMock}
  alias Lyreboard.{Images, Margin, Notes, Space}
  alias Lyreboard.Margin.MarginNote

  setup :set_mox_global
  setup :verify_on_exit!

  @png File.read!("test/support/fixtures/feather.png")

  setup do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Shopping"})
    {:ok, image} = Images.store(Space.owner(), note.id, @png)
    %{note: note, src: "/images/#{image.id}"}
  end

  defp json(map),
    do:
      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => Jason.encode!(map)}]
       }}

  describe "pictures as image blocks" do
    test "a picture the space may load becomes a base64 image block", %{src: src} do
      assert [%{type: "image", source: %{type: "base64", media_type: "image/png", data: data}}] =
               Pictures.blocks(Space.owner(), [src])

      assert Base.decode64!(data) == @png
    end

    test "another space's picture, or anything else, is never sent", %{src: src} do
      assert Pictures.blocks(Space.demo("v1"), [src]) == []
      assert Pictures.blocks(Space.owner(), ["https://evil.example/x.png", nil, 3]) == []
    end

    test "at most two", %{note: note, src: src} do
      {:ok, b} = Images.store(Space.owner(), note.id, @png)
      {:ok, c} = Images.store(Space.owner(), note.id, @png)

      assert length(Pictures.blocks(Space.owner(), [src, "/images/#{b.id}", "/images/#{c.id}"])) ==
               2
    end
  end

  describe "Read list" do
    test "sends the picture to Sonnet 5.6 and returns the items", %{src: src} do
      expect(ProviderMock, :request, fn req, config ->
        assert req.model == "claude-sonnet-5-6"
        assert config[:agent] == :read_list
        [%{content: [%{type: "image"}, %{type: "text"}]}] = req.messages
        json(%{found: true, items: [" Milk ", "Eggs", ""]})
      end)

      {:ok, block} = Pictures.block(Space.owner(), src)
      assert {:ok, ["Milk", "Eggs"]} = ReadList.run(block, space: Space.owner())
    end

    test "no list in the picture: no items, nothing invented", %{src: src} do
      expect(ProviderMock, :request, fn _, _ -> json(%{found: false, items: ["a cat"]}) end)
      {:ok, block} = Pictures.block(Space.owner(), src)
      assert {:ok, []} = ReadList.run(block)
    end
  end

  describe "Q? with pictures" do
    test "the note's pictures go with the question, and to-dos come back", %{note: note, src: src} do
      parent = self()

      expect(ProviderMock, :request, fn req, _ ->
        [%{content: blocks}] = req.messages
        send(parent, {:blocks, Enum.map(blocks, & &1.type)})
        json(%{answer: "A shopping list.", queries: [], todos: ["Milk", "Eggs"]})
      end)

      {:ok, %{id: id}} = Margin.ask(note.id, "Q? make these to-dos", "", nil, [src])
      assert_receive {:blocks, ["image", "text"]}, 2_000
      assert eventually(fn -> Repo.get!(MarginNote, id).todos == ["Milk", "Eggs"] end)
    end

    test "no pictures: just the text, as before", %{note: note} do
      parent = self()

      expect(ProviderMock, :request, fn req, _ ->
        [%{content: blocks}] = req.messages
        send(parent, {:blocks, Enum.map(blocks, & &1.type)})
        json(%{answer: "a", queries: [], todos: []})
      end)

      {:ok, _} = Margin.ask(note.id, "Q? anything", "")
      assert_receive {:blocks, ["text"]}, 2_000
    end
  end

  defp eventually(fun, tries \\ 100) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(20) && eventually(fun, tries - 1)
    end
  end
end
