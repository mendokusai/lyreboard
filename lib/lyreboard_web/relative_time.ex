defmodule LyreboardWeb.RelativeTime do
  @moduledoc "Short, human 'edited' times for the note list."

  @months ~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)

  @spec format(DateTime.t(), DateTime.t()) :: String.t()
  def format(%DateTime{} = then, %DateTime{} = now \\ DateTime.utc_now()) do
    seconds = max(DateTime.diff(now, then), 0)

    cond do
      seconds < 60 -> "just now"
      seconds < 3600 -> "#{div(seconds, 60)}m ago"
      seconds < 86_400 and same_day?(then, now) -> "#{div(seconds, 3600)}h ago"
      Date.diff(DateTime.to_date(now), DateTime.to_date(then)) == 1 -> "yesterday"
      seconds < 86_400 -> "#{div(seconds, 3600)}h ago"
      then.year == now.year -> "#{then.day} #{month(then)}"
      true -> "#{then.day} #{month(then)} #{then.year}"
    end
  end

  defp same_day?(a, b), do: DateTime.to_date(a) == DateTime.to_date(b)
  defp month(%DateTime{month: m}), do: Enum.at(@months, m - 1)
end
