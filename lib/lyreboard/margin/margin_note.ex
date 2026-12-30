defmodule Lyreboard.Margin.MarginNote do
  @moduledoc "A margin note beside one line (`anchor`) of a note."
  use Ecto.Schema
  import Ecto.Changeset

  @kinds ~w(notice question)
  @statuses ~w(offered thinking proposed researching answered todo dismissed inserted failed skipped)

  schema "margin_notes" do
    belongs_to :note, Lyreboard.Notes.Note
    field :anchor, :string
    field :kind, :string
    field :status, :string
    field :prompt, :string
    field :todo, :string
    field :focus, :string
    field :answer, :string
    field :research, :string
    field :queries, {:array, :string}, default: []
    field :todos, {:array, :string}, default: []
    field :sources, {:array, :map}, default: []
    field :error, :string

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(margin_note, attrs) do
    margin_note
    |> cast(attrs, [
      :anchor,
      :kind,
      :status,
      :prompt,
      :todo,
      :focus,
      :answer,
      :research,
      :queries,
      :todos,
      :sources,
      :error
    ])
    |> validate_required([:anchor, :kind, :status])
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:status, @statuses)
  end
end
