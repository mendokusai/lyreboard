defmodule Lyreboard.Demo do
  @moduledoc """
  Demo mode: anyone can try Lyreboard without an account, in a sandbox of
  their own (a `demo:<visitor>` space). Each sandbox is seeded with notes that
  show every feature (a typo to fix, a line the margin agent has already
  noticed, a `Q?` line to ask) and is wiped a day after its last edit.
  Agent runs come out of the daily `Lyreboard.Budget`.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Margin, Notes, Repo, Space}
  alias Lyreboard.Notes.Note

  @wipe_after_hours 24

  @noticed "not sure if the ferry runs on New Year's Day"

  @notes [
    {"Weekend plans",
     [
       "We should recieve the new tent on Friday, so pack the car that night.",
       @noticed,
       "Q? how long do prawns keep in an esky",
       "Pack the sunscreen and the good picnic rug."
     ]},
    {"Start here",
     [
       "This is your own Lyreboard sandbox. Nobody else sees it, and it's wiped a day after you last write in it.",
       "Type-ahead learns a writer's words. This demo has learned a holiday-planning notebook: try typing \"Pack the\" or \"the fer\" and tap the grey text.",
       "Spelling never auto-corrects: a fix floats above a misspelt word and you tap it if you agree. There's one in Weekend plans.",
       "Finish a line starting with Q? to ask the margin agent, T? to make a to-do, or P? to add a picture right there. Or select some words and tap Ask the margin.",
       "Finish a line with I? and the note becomes an issue: Open, Doing, Done. Its to-dos are its tasks, and they have their own filter in the list. Tap Issues there to find Porch light.",
       "Agent work shows everything the margin agent noticed, thought, searched and found."
     ]}
  ]

  # An issue, with its tasks, so the list shows labels and the filter.
  @issue {"Porch light flickers", "doing",
          ["Started after the storm on Tuesday. Probably the switch, not the bulb."],
          [
            "swap the bulb to rule it out",
            "check the switch wiring",
            "call the electrician if it's the switch"
          ]}

  @doc "Give a visitor's sandbox its starting notes (once)."
  def seed("demo:" <> _ = space) do
    if Notes.list_notes(space) == [] do
      seed_issue(space, @issue)
      Enum.each(@notes, &seed_note(space, &1))
    end

    :ok
  end

  defp seed_issue(space, {title, status, lines, todos}) do
    {:ok, note} = Notes.create_note(space, %{title: title, body: Enum.join(lines, "\n")})
    {:ok, _} = Lyreboard.Issues.set_status(space, note.id, status)
    Enum.each(todos, &Lyreboard.Issues.add_todo(space, note.id, &1))
    :ok = Lyreboard.Issues.set_todo(space, note.id, 0, true)
  end

  defp seed_note(space, {title, lines}) do
    {:ok, note} = Notes.create_note(space, %{title: title, body: Enum.join(lines, "\n")})
    if @noticed in lines, do: offer_noticed(note)
  end

  # A margin card already waiting, so the agent shows itself straight away.
  defp offer_noticed(note) do
    {:ok, _} =
      Margin.offer(
        note.id,
        @noticed,
        "want me to check the timetable?",
        "Check the New Year's Day ferry timetable"
      )
  end

  @doc """
  Wipe whole sandboxes in which nothing was written for a day (never single
  notes from a sandbox still in use). Returns how many notes went.
  """
  def sweep(now \\ DateTime.utc_now()) do
    cutoff = DateTime.add(now, -@wipe_after_hours, :hour)

    stale_spaces =
      from(n in Note,
        where: like(n.space, "demo:%"),
        group_by: n.space,
        having: max(n.updated_at) < ^cutoff,
        select: n.space
      )
      |> Repo.all()

    wiped =
      for space <- stale_spaces,
          true = Space.demo?(space),
          note <- Repo.all(from n in Note, where: n.space == ^space),
          reduce: 0 do
        count -> if match?({:ok, _}, Notes.delete_note(note)), do: count + 1, else: count
      end

    # Their visitors' sessions go too (they'd land in an empty sandbox).
    Repo.delete_all(from s in "sessions", where: s.space in ^stale_spaces)
    # …and their agents' tokens (they'd write into a wiped sandbox).
    Repo.delete_all(from t in "agent_tokens", where: t.space in ^stale_spaces)
    :ok = Lyreboard.OAuth.delete_spaces(stale_spaces)
    wiped
  end
end
