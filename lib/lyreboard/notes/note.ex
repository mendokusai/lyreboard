defmodule Lyreboard.Notes.Note do
  @moduledoc """
  A single document. In S0 its content is plain text; S1 adds Yjs state.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @timestamps_opts [type: :utc_datetime_usec]

  schema "notes" do
    field :title, :string, default: ""
    field :body, :string, default: ""
    # Collaborative state (Yjs). Written only by Lyreboard.Collab, never cast from user input.
    field :yjs_state, :binary
    # Whose note (Lyreboard.Space). Set on create, never cast from user input.
    field :space, :string, default: "owner"
    # nil, or an issue status: "open" | "doing" | "done" (Lyreboard.Issues)
    field :status, :string
    # derived from the document's checklists on every save
    field :todos, {:array, :map}, default: []
    # Soft delete: set when deleted (hidden everywhere), cleared on restore.
    field :deleted_at, :utc_datetime_usec

    timestamps()
  end

  @doc false
  def changeset(note, attrs) do
    note
    |> cast(attrs, [:title, :body], empty_values: [])
    |> update_change(:title, &(&1 || ""))
    |> update_change(:body, &(&1 || ""))
    |> validate_length(:title,
      max: 200,
      message: "Titles can be up to 200 characters. Move the rest into the note."
    )
  end

  @doc "The title to show in lists: the title, else the body's first line, else \"Untitled\"."
  def display_title(%__MODULE__{title: title, body: body}) do
    first_line = body |> to_string() |> String.split("\n", parts: 2) |> hd()

    [title, first_line]
    |> Enum.map(&String.trim(to_string(&1)))
    |> Enum.find("Untitled", &(&1 != ""))
  end

  @doc "Words in the body, split on any whitespace."
  def word_count(%__MODULE__{body: body}) do
    body |> to_string() |> String.split() |> length()
  end
end
