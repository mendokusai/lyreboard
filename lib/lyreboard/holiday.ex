defmodule Lyreboard.Holiday do
  @moduledoc """
  Holiday mode, "Xmas cheer to the max": a deliberately over-the-top theme
  that exists only in season. In season it's offered in the picker, and
  devices that haven't chosen a timber get it; out of season it's gone. `config :lyreboard, :holiday`
  is `:auto` (by date), `:on` or `:off` (the e2e suite turns it off so its
  pictures and contrast checks stay on the everyday timbers).
  """

  @doc "1 December to 5 January."
  def season?(%Date{month: 12}), do: true
  def season?(%Date{month: 1, day: day}), do: day <= 5
  def season?(%Date{}), do: false

  @doc """
  Identifies one season (the year its December falls in). A theme chosen
  during a season sticks for that season; next season starts on Holiday
  again.
  """
  def season_key(date \\ Date.utc_today())
  def season_key(%Date{month: 1, year: year}), do: Integer.to_string(year - 1)
  def season_key(%Date{year: year}), do: Integer.to_string(year)

  def active?(date \\ Date.utc_today(), mode \\ Application.get_env(:lyreboard, :holiday, :auto))
  def active?(_date, :on), do: true
  def active?(_date, :off), do: false
  def active?(date, :auto), do: season?(date)
end
