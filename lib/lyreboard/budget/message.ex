defmodule Lyreboard.Budget.Message do
  @moduledoc """
  What people are told when a limit stops something, in one voice: whose
  limit it was (their share, everyone's, or the owner's seatbelt) and when it
  comes back. Limits reset at midnight UTC, so "tomorrow" would be wrong in
  most time zones; we say how long instead.
  """
  alias Lyreboard.Budget

  @doing %{
    think: "think that one through",
    research: "look that up",
    spelling: "check spelling",
    image: "add more pictures",
    sandbox: "make you a sandbox",
    mcp: "run that",
    notice: "leave margin notes",
    read_list: "read that list",
    describe: "describe that picture",
    voice: "write up voice notes"
  }

  @share %{
    think: "Q? answers",
    research: "web lookups",
    spelling: "spell-checks",
    image: "pictures",
    sandbox: "new sandboxes",
    mcp: "agent calls",
    notice: "margin notes",
    read_list: "list readings",
    describe: "picture descriptions",
    voice: "voice notes"
  }

  @doc "The message for `space` being stopped from `agent` (call after a refused spend)."
  def for(space, agent, now \\ DateTime.utc_now()) do
    back = back_in(now)

    case Budget.why(space, agent) do
      :seatbelt ->
        "You've hit your daily seatbelt, so the agents are taking five. They're back #{back} " <>
          "(or raise owner_dollars in the Budget config)."

      :yours ->
        "That's your share of #{Map.fetch!(@share, agent)} for today: the demo stays free by " <>
          "sharing it around. It refills #{back}."

      :everyone ->
        "Sorry friend, Lyreboard's a bit too popular to #{Map.fetch!(@doing, agent)} right now. " <>
          "Today's allowance is all used up; try again #{back}?"
    end
  end

  @doc "When limits reset (midnight UTC), from `now`, in words."
  def back_in(now \\ DateTime.utc_now()) do
    midnight = DateTime.new!(Date.add(DateTime.to_date(now), 1), ~T[00:00:00], "Etc/UTC")

    case div(DateTime.diff(midnight, now, :minute) + 30, 60) do
      0 -> "within the hour"
      1 -> "in about an hour"
      n -> "in about #{n} hours"
    end
  end
end
