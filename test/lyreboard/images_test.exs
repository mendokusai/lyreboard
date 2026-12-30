defmodule Lyreboard.ImagesTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Budget, Images, Notes, Space}

  @png File.read!("test/support/fixtures/feather.png")

  setup do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Pics"})
    %{note: note}
  end

  test "stores an image for a note in its space, and only that space can read it", %{note: note} do
    assert {:ok, image} = Images.store(Space.owner(), note.id, @png)
    assert image.content_type == "image/png"
    assert {:ok, _image, path} = Images.fetch(Space.owner(), image.id)
    assert File.read!(path) == @png
    assert Images.fetch(Space.demo("v1"), image.id) == :error
    assert Images.fetch(Space.owner(), Ecto.UUID.generate()) == :error
  end

  test "can't attach to a note in another space", %{note: note} do
    assert {:error, :not_found} = Images.store(Space.demo("v1"), note.id, @png)
  end

  test "only real images: the bytes decide, not the name; no SVG", %{note: note} do
    assert {:error, :not_an_image} =
             Images.store(Space.owner(), note.id, "<svg onload=alert(1)></svg>")

    assert {:error, :not_an_image} = Images.store(Space.owner(), note.id, "plain text")

    assert {:ok, %{content_type: "image/jpeg"}} =
             Images.store(Space.owner(), note.id, <<0xFF, 0xD8, 0xFF, 0xE0, 0, 0>>)
  end

  test "has a size limit", %{note: note} do
    big = @png <> :binary.copy(<<0>>, 6 * 1024 * 1024)
    assert {:error, :too_large} = Images.store(Space.owner(), note.id, big)
  end

  test "demo visitors have an image allowance" do
    previous = Application.get_env(:lyreboard, Budget)
    Application.put_env(:lyreboard, Budget, global: %{image: 10}, per_visitor: %{image: 1})
    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)

    space = Space.demo("v1")
    {:ok, note} = Notes.create_note(space, %{title: "d"})
    assert {:ok, _} = Images.store(space, note.id, @png)
    assert {:error, :budget_exhausted} = Images.store(space, note.id, @png)
  end

  test "deleting a note deletes its images and their files", %{note: note} do
    {:ok, image} = Images.store(Space.owner(), note.id, @png)
    {:ok, _, path} = Images.fetch(Space.owner(), image.id)
    {:ok, _} = Notes.delete_note(note)
    refute File.exists?(path)
    assert Images.fetch(Space.owner(), image.id) == :error
  end
end
