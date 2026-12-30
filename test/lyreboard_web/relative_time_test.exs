defmodule LyreboardWeb.RelativeTimeTest do
  use ExUnit.Case, async: true

  alias LyreboardWeb.RelativeTime

  @now ~U[2026-12-26 12:00:00.000000Z]

  defp ago(seconds), do: DateTime.add(@now, -seconds)

  test "very recent edits read as 'just now'" do
    assert RelativeTime.format(ago(30), @now) == "just now"
  end

  test "minutes and hours are short" do
    assert RelativeTime.format(ago(5 * 60), @now) == "5m ago"
    assert RelativeTime.format(ago(3 * 3600), @now) == "3h ago"
  end

  test "yesterday, then a date this year, then a full date" do
    assert RelativeTime.format(~U[2026-12-25 09:00:00Z], @now) == "yesterday"
    assert RelativeTime.format(~U[2026-11-02 09:00:00Z], @now) == "2 Nov"
    assert RelativeTime.format(~U[2025-11-02 09:00:00Z], @now) == "2 Nov 2025"
  end

  test "a clock slightly ahead never shows a negative time" do
    assert RelativeTime.format(DateTime.add(@now, 20), @now) == "just now"
  end
end
