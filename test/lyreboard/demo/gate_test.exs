defmodule Lyreboard.Demo.GateTest do
  @moduledoc "A demo visitor out of budget never reaches the model, and is told why."
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.{Budget, Margin, Notes, Space}
  alias Lyreboard.Companion.{ProviderMock, Spellcheck}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    previous = Application.get_env(:lyreboard, Budget)
    Application.put_env(:lyreboard, Budget, global: %{}, per_visitor: %{})
    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)

    space = Space.demo("broke")
    {:ok, note} = Notes.create_note(space, %{title: "t", body: "x"})
    Phoenix.PubSub.subscribe(Lyreboard.PubSub, Margin.topic(note.id))
    %{note: note, space: space}
  end

  test "spelling: no model call, no corrections", %{space: space} do
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)
    assert {:resting, message} = Spellcheck.check(space, "Teh lyrebird recieves")
    assert message =~ "spell"
  end

  test "noticing: no model call, no card", %{note: note} do
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)
    :ok = Margin.notice(note.id, "not sure if this works at all", "")
    refute_receive {:margin, %{status: "offered"}}, 200
  end

  test "asking: no model call, and the card says the companion is resting", %{note: note} do
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)
    {:ok, _} = Margin.ask(note.id, "Q? ponies", "")
    assert_receive {:margin, %{status: "failed", error: error}}, 1_000
    assert error =~ "your share"
  end

  test "researching: no model call either", %{note: note} do
    expect(ProviderMock, :request, 0, fn _, _ -> flunk("no call") end)
    {:ok, m} = Margin.offer(note.id, "Q? ponies", nil, nil)
    {:ok, m} = Margin.update(m, %{status: "proposed", answer: "a", queries: ["q"]})
    {:ok, _} = Margin.approve(m.id, ["q"])
    assert_receive {:margin, %{status: "failed", error: error}}, 1_000
    assert error =~ "your share"
  end
end
