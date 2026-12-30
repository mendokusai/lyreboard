defmodule Lyreboard.Images do
  @moduledoc """
  Images in notes, stored privately on the server: only the note's space (the
  owner, or that demo sandbox) can load them. The bytes decide what an image
  is (PNG, JPEG, GIF or WebP; never SVG, which can carry script), not the
  file name. Files live in the uploads directory, one per image id.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Budget, Notes, Repo}

  @max_bytes 5 * 1024 * 1024

  defmodule Image do
    @moduledoc false
    use Ecto.Schema

    @primary_key {:id, :binary_id, autogenerate: true}
    schema "images" do
      field :note_id, :integer
      field :space, :string
      field :content_type, :string
      field :byte_size, :integer
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  def max_bytes, do: @max_bytes

  @spec store(String.t(), integer(), binary()) ::
          {:ok, Image.t()} | {:error, :not_found | :not_an_image | :too_large | :budget_exhausted}
  def store(space, note_id, bytes) when is_binary(bytes) do
    with :ok <- not_guest(space),
         %Notes.Note{} = note <- Notes.get_note(space, note_id) || {:error, :not_found},
         :ok <- check_size(bytes),
         {:ok, content_type} <- sniff(bytes),
         :ok <- Budget.spend(space, :image) do
      image =
        Repo.insert!(%Image{
          note_id: note.id,
          space: space,
          content_type: content_type,
          byte_size: byte_size(bytes)
        })

      File.mkdir_p!(dir())
      File.write!(path(image.id), bytes)
      {:ok, image}
    end
  end

  @doc "An image the space may load, with the path to its bytes."
  def fetch(space, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %Image{} = image <- Repo.get(Image, uuid),
         # readable by whoever can open its note (the owner, or a guest of it)
         %Notes.Note{} <- Notes.get_note(space, image.note_id),
         true <- File.exists?(path(uuid)) do
      {:ok, image, path(uuid)}
    else
      _ -> :error
    end
  end

  @doc "Delete a note's image files (their rows go with the note)."
  def delete_for_note(note_id) do
    for id <- Repo.all(from i in Image, where: i.note_id == ^note_id, select: i.id) do
      File.rm(path(id))
    end

    :ok
  end

  # Guests of a shared note can see its images but not add any.
  defp not_guest(space),
    do: if(Lyreboard.Space.guest?(space), do: {:error, :not_allowed}, else: :ok)

  defp check_size(bytes) when byte_size(bytes) > @max_bytes, do: {:error, :too_large}
  defp check_size(_), do: :ok

  defp sniff(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _::binary>>), do: {:ok, "image/png"}
  defp sniff(<<0xFF, 0xD8, 0xFF, _::binary>>), do: {:ok, "image/jpeg"}
  defp sniff(<<"GIF8", _::binary>>), do: {:ok, "image/gif"}
  defp sniff(<<"RIFF", _::binary-size(4), "WEBP", _::binary>>), do: {:ok, "image/webp"}
  defp sniff(_), do: {:error, :not_an_image}

  defp dir, do: Application.fetch_env!(:lyreboard, :uploads_dir)
  defp path(id), do: Path.join(dir(), id)
end
