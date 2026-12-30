defmodule Lyreboard.Companion.FakeProvider do
  @moduledoc """
  A deterministic stand-in for Claude, used by the e2e suite (and CI) via
  `LYREBOARD_FAKE_COMPANION=1`. Never used in production. For spelling
  requests it "corrects" a fixed list of misspellings found in the paragraph.
  The margin agents answer by rule: lines saying "look into" / "not sure"
  get a note; thinking and research return fixed text.
  """
  @behaviour Lyreboard.Companion.Provider

  @misspellings %{
    "teh" => "the",
    "recieve" => "receive",
    "recieved" => "received",
    "seperate" => "separate",
    "definately" => "definitely",
    "wierd" => "weird"
  }

  @impl true
  def request(req, config) do
    case Keyword.get(config, :agent) do
      :notice ->
        notice(req)

      :think ->
        if pictures?(req),
          do:
            json(%{
              answer: "The photo is a shopping list: milk, eggs and bread.",
              queries: [],
              todos: ["Milk", "Eggs", "Bread"]
            }),
          else:
            json(%{
              answer: "Ponies are small horses, under 14.2 hands.",
              queries: ["pony height limit", "pony vs horse"],
              todos: []
            })

      :read_list ->
        json(%{found: true, items: ["Milk", "Eggs", "Bread"]})

      :describe ->
        json(%{alt: "A handwritten shopping list: milk, eggs and bread."})

      :research ->
        research()

      _ ->
        spelling(req)
    end
  end

  defp pictures?(%{messages: [%{content: blocks} | _]}) when is_list(blocks),
    do: Enum.any?(blocks, &match?(%{type: "image"}, &1))

  defp pictures?(_), do: false

  defp notice(%{messages: [%{content: content} | _]}) do
    line =
      case Regex.run(~r{<line>(.*)</line>}s, content),
        do: (
          [_, l] -> l
          _ -> ""
        )

    if line =~ ~r/look into|not sure/i,
      do:
        json(%{
          worth: true,
          note: "look into that?",
          todo: "Look into " <> String.replace(line, ~r/^.*?(look into|not sure( if)?)\s*/i, "")
        }),
      else: json(%{worth: false, note: "", todo: ""})
  end

  defp research do
    {:ok,
     %{
       "stop_reason" => "end_turn",
       "content" => [
         %{"type" => "server_tool_use", "id" => "s1", "name" => "web_search", "input" => %{}},
         %{
           "type" => "text",
           "text" => "A pony is under 14.2 hands at the withers.",
           "citations" => [
             %{
               "type" => "web_search_result_location",
               "url" => "https://example.org/ponies",
               "title" => "Pony (example)"
             }
           ]
         }
       ]
     }}
  end

  defp json(map),
    do:
      {:ok,
       %{
         "stop_reason" => "end_turn",
         "content" => [%{"type" => "text", "text" => Jason.encode!(map)}]
       }}

  defp spelling(%{messages: [%{content: content} | _]}) do
    paragraph =
      case Regex.run(~r{<paragraph>(.*)</paragraph>}s, content) do
        [_, p] -> p
        _ -> ""
      end

    corrections =
      for [word] <- Regex.scan(~r/[\p{L}']+/u, paragraph),
          suggestion = Map.get(@misspellings, String.downcase(word)),
          uniq: true,
          do: %{word: word, suggestion: match_case(word, suggestion)}

    {:ok,
     %{
       "stop_reason" => "end_turn",
       "content" => [%{"type" => "text", "text" => Jason.encode!(%{corrections: corrections})}]
     }}
  end

  defp match_case(<<first::utf8, _::binary>> = word, suggestion) do
    if String.upcase(<<first::utf8>>) == <<first::utf8>> and word != String.downcase(word),
      do: String.capitalize(suggestion),
      else: suggestion
  end
end
