defmodule Lyreboard.HolidayTest do
  use ExUnit.Case, async: true

  alias Lyreboard.Holiday

  test "the season runs from 1 December to 5 January" do
    assert Holiday.season?(~D[2026-12-01])
    assert Holiday.season?(~D[2026-12-25])
    assert Holiday.season?(~D[2027-01-05])
    refute Holiday.season?(~D[2027-01-06])
    refute Holiday.season?(~D[2026-11-30])
    refute Holiday.season?(~D[2026-07-25])
  end

  test "each season has a key: the year it starts in December" do
    assert Holiday.season_key(~D[2026-12-01]) == "2026"
    assert Holiday.season_key(~D[2027-01-05]) == "2026"
    assert Holiday.season_key(~D[2027-12-24]) == "2027"
  end

  test "config can force it on or off" do
    assert Holiday.active?(~D[2026-07-01], :on)
    refute Holiday.active?(~D[2026-12-25], :off)
    assert Holiday.active?(~D[2026-12-25], :auto)
  end
end
