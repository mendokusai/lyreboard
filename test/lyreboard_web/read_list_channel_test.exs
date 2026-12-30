defmodule LyreboardWeb.ReadListChannelTest do
  use LyreboardWeb.ConnCase, async: false

  import Mox
  require Phoenix.ChannelTest
  import Phoenix.ChannelTest, only: [subscribe_and_join: 3]
  alias Lyreboard.{Budget, Images, Notes, Sharing, Space}
  alias Lyreboard.Companion.ProviderMock
  alias LyreboardWeb.{Access, NoteChannel, UserSocket}

  @png File.read!("test/support/fixtures/feather.png")

  setup :set_mox_global
  setup :verify_on_exit!

  defp join(space, note_id, session) do
    Lyreboard.Repo.insert_all("sessions", [
      %{id: session, space: space, inserted_at: DateTime.utc_now()}
    ])

    {:ok, socket} =
      Phoenix.ChannelTest.connect(UserSocket, %{
        "token" => Access.socket_token(LyreboardWeb.Endpoint, space, session)
      })

    {:ok, _, joined} = subscribe_and_join(socket, NoteChannel, "note:#{note_id}")
    joined
  end

  defp read_list(joined, src, event \\ "read_list") do
    ref = Phoenix.ChannelTest.push(joined, event, %{"src" => src})
    Phoenix.ChannelTest.assert_reply(ref, status, reply, 5_000)
    {status, reply}
  end

  defp json(map),
    do:
      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => Jason.encode!(map)}]
       }}

  test "the owner gets the list's items back" do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Shop"})
    {:ok, image} = Images.store(Space.owner(), note.id, @png)
    expect(ProviderMock, :request, fn _, _ -> json(%{found: true, items: ["Milk", "Eggs"]}) end)

    assert {:ok, %{items: ["Milk", "Eggs"]}} =
             read_list(join(Space.owner(), note.id, "s1"), "/images/#{image.id}")
  end

  test "another space's picture isn't read" do
    {:ok, theirs} = Notes.create_note(Space.owner(), %{title: "Private"})
    {:ok, image} = Images.store(Space.owner(), theirs.id, @png)
    {:ok, mine} = Notes.create_note(Space.demo("v1"), %{title: "Mine"})
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)

    assert {:ok, %{error: _}} =
             read_list(join(Space.demo("v1"), mine.id, "s2"), "/images/#{image.id}")
  end

  test "share guests can't use it" do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Shared"})
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    joined = join(Sharing.space(share), note.id, "s3")
    assert {:error, %{reason: "forbidden"}} = read_list(joined, "/images/x")
  end

  test "at a limit: no model call, and the friendly message" do
    previous = Application.get_env(:lyreboard, Budget)

    Application.put_env(
      :lyreboard,
      Budget,
      Keyword.merge(previous, per_visitor: Map.put(previous[:per_visitor], :read_list, 0))
    )

    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)

    {:ok, note} = Notes.create_note(Space.demo("v1"), %{title: "Shop"})
    {:ok, image} = Images.store(Space.demo("v1"), note.id, @png)
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)

    assert {:ok, %{resting: msg}} =
             read_list(join(Space.demo("v1"), note.id, "s4"), "/images/#{image.id}")

    assert msg =~ "your share of list readings"
  end

  test "Describe gives the picture alt text, on Haiku" do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Shop"})
    {:ok, image} = Images.store(Space.owner(), note.id, @png)

    expect(ProviderMock, :request, fn req, config ->
      assert req.model == "claude-haiku-5-5"
      assert config[:agent] == :describe
      json(%{alt: "  A feather on a red background.  "})
    end)

    assert {:ok, %{alt: "A feather on a red background."}} =
             read_list(join(Space.owner(), note.id, "s5"), "/images/#{image.id}", "describe")
  end

  test "share guests can't Describe either" do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Shared"})
    {:ok, share} = Sharing.create(Space.owner(), note.id)
    joined = join(Sharing.space(share), note.id, "s6")
    assert {:error, %{reason: "forbidden"}} = read_list(joined, "/images/x", "describe")
  end
end
