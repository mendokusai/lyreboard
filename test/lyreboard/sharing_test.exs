defmodule Lyreboard.SharingTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Budget, Images, Notes, Sharing, Space}

  @png File.read!("test/support/fixtures/feather.png")

  setup do
    {:ok, shared} = Notes.create_note(Space.owner(), %{title: "Plans", body: "lunch at noon"})
    {:ok, private} = Notes.create_note(Space.owner(), %{title: "Private", body: "zanzibarquokka"})
    %{shared: shared, private: private}
  end

  test "sharing a note gives one link, valid for 7 days; sharing again returns the same link",
       %{shared: shared} do
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    assert byte_size(share.token) >= 24
    days = DateTime.diff(share.expires_at, DateTime.utc_now(), :day)
    assert days in 6..7
    assert {:ok, ^share} = Sharing.create(Space.owner(), shared.id)
  end

  test "only a note's own space can share it; guests can't share", %{shared: shared} do
    assert {:error, :not_found} = Sharing.create(Space.demo("v1"), shared.id)
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    assert {:error, :not_allowed} = Sharing.create(Sharing.space(share), shared.id)
  end

  test "a guest reaches exactly the shared note, nothing else", %{
    shared: shared,
    private: private
  } do
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    guest = Sharing.space(share)
    assert Space.guest?(guest) and Space.valid?(guest)

    assert [%{id: id}] = Notes.list_notes(guest)
    assert id == shared.id
    assert Notes.get_note(guest, shared.id)
    assert Notes.get_note(guest, private.id) == nil
    assert Notes.search(guest, "zanzibarquokka") == []
    refute guest |> Notes.all_texts() |> Enum.join(" ") =~ "zanzibarquokka"
    assert {:error, :not_allowed} = Notes.create_note(guest, %{title: "x"})
  end

  test "guests never spend on agents or images", %{shared: shared} do
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    guest = Sharing.space(share)

    for agent <- [:notice, :spelling, :think, :research, :image],
        do: assert({:error, :budget_exhausted} = Budget.spend(guest, agent))

    assert {:error, :not_allowed} = Images.store(guest, shared.id, @png)
  end

  test "a guest can see the shared note's images", %{shared: shared, private: private} do
    {:ok, here} = Images.store(Space.owner(), shared.id, @png)
    {:ok, elsewhere} = Images.store(Space.owner(), private.id, @png)
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    guest = Sharing.space(share)
    assert {:ok, _, _} = Images.fetch(guest, here.id)
    assert Images.fetch(guest, elsewhere.id) == :error
  end

  test "an expired link opens nothing", %{shared: shared} do
    {:ok, share} = Sharing.create(Space.owner(), shared.id)

    Repo.update!(
      Ecto.Changeset.change(share, expires_at: DateTime.add(DateTime.utc_now(), -1, :hour))
    )

    assert Sharing.find_active(share.token) == nil
    assert Notes.get_note(Sharing.space(share), shared.id) == nil
    # and sharing again makes a fresh link
    {:ok, fresh} = Sharing.create(Space.owner(), shared.id)
    refute fresh.token == share.token
  end

  test "stopping sharing ends the link and the guests' sessions", %{shared: shared} do
    {:ok, share} = Sharing.create(Space.owner(), shared.id)
    guest = Sharing.space(share)

    Repo.insert_all("sessions", [
      %{id: "guest-session", space: guest, inserted_at: DateTime.utc_now()}
    ])

    LyreboardWeb.Endpoint.subscribe("session_socket:guest-session")

    :ok = Sharing.stop(Space.owner(), shared.id)
    assert Sharing.find_active(share.token) == nil
    assert Notes.get_note(guest, shared.id) == nil

    assert_receive %Phoenix.Socket.Broadcast{
      topic: "session_socket:guest-session",
      event: "disconnect"
    }

    refute Repo.exists?(from s in "sessions", where: s.id == "guest-session")
  end
end
