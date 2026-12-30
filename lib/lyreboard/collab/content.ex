defmodule Lyreboard.Collab.Content do
  @moduledoc """
  Bridges a Note's collaborative Yjs document and its plain-text body.

  The editor (TipTap/ProseMirror via y-prosemirror) stores its document in the
  XML fragment named `field/0`: block elements (paragraph, heading, listItem…)
  containing XmlText. This module

    * seeds an empty document from an existing plain-text body (one paragraph
      per line), and
    * extracts plain text (one line per text block) for the list preview,
      word count and the companion agents.
  """

  alias Yex.{Doc, XmlElement, XmlElementPrelim, XmlFragment, XmlText, XmlTextPrelim}

  @field "default"

  @doc "The XML fragment the editor binds to (TipTap's default)."
  def field, do: @field

  @doc "Write `body` into an empty document, one paragraph per line."
  @spec seed(Doc.t(), String.t()) :: :ok | {:error, :not_empty}
  def seed(%Doc{} = doc, body) when is_binary(body) do
    fragment = Doc.get_xml_fragment(doc, @field)

    cond do
      XmlFragment.length(fragment) > 0 ->
        {:error, :not_empty}

      body == "" ->
        :ok

      true ->
        Doc.transaction(doc, fn ->
          Enum.each(String.split(body, "\n"), &push_paragraph(fragment, &1))
        end)

        :ok
    end
  end

  defp push_paragraph(fragment, ""),
    do: XmlFragment.push(fragment, XmlElementPrelim.new("paragraph", []))

  defp push_paragraph(fragment, line),
    do: XmlFragment.push(fragment, XmlElementPrelim.new("paragraph", [XmlTextPrelim.from(line)]))

  @doc "The document's to-dos (checklist items), in order."
  @spec todos(Doc.t()) :: [%{String.t() => term()}]
  def todos(%Doc{} = doc) do
    for item <- task_items(doc) do
      %{"text" => item |> blocks() |> Enum.join(" ") |> String.trim(), "done" => checked?(item)}
    end
  end

  @doc "Tick or untick the to-do at `index`."
  def set_todo(%Doc{} = doc, index, done) when is_integer(index) and is_boolean(done) do
    case Enum.at(task_items(doc), index) do
      nil -> {:error, :not_found}
      item -> XmlElement.insert_attribute(item, "checked", done)
    end
  end

  @doc "Add a to-do at the end of the document, as its own checklist."
  def append_todo(%Doc{} = doc, text) when is_binary(text) do
    item =
      XmlElementPrelim.new(
        "taskItem",
        [XmlElementPrelim.new("paragraph", [XmlTextPrelim.from(text)])],
        %{"checked" => false}
      )

    doc
    |> Doc.get_xml_fragment(@field)
    |> XmlFragment.push(XmlElementPrelim.new("taskList", [item]))
  end

  @doc """
  Replace the first occurrence of `find` (within one run of text) with
  `replacement`, keeping everything around it.
  """
  def replace_text(%Doc{} = doc, find, replacement)
      when is_binary(find) and find != "" and is_binary(replacement) do
    doc
    |> Doc.get_xml_fragment(@field)
    |> XmlFragment.tree_walker(&match?(%XmlText{}, &1))
    |> Enum.find_value({:error, :not_found}, &replace_in_text(&1, find, replacement))
  end

  def replace_text(%Doc{}, _find, _replacement), do: {:error, :invalid}

  # Match against the visible text (formatting is attributes, not text). Runs
  # of text between embeds are searched; a match may cross formatting changes.
  # y_ex positions are UTF-8 byte offsets (an embed counts as one), and a match
  # of valid UTF-8 never starts mid-character.
  defp replace_in_text(text, find, replacement) do
    text
    |> XmlText.to_delta()
    |> text_runs()
    |> Enum.find_value(fn {start, run} ->
      case :binary.match(run, find) do
        {byte, length} ->
          XmlText.delete(text, start + byte, length)
          XmlText.insert(text, start + byte, replacement)
          :ok

        :nomatch ->
          nil
      end
    end)
  end

  # [{start offset, text}] for each stretch of text between embeds.
  defp text_runs(delta) do
    {runs, current, start, offset} =
      Enum.reduce(delta, {[], "", 0, 0}, fn
        %{insert: s}, {runs, current, start, offset} when is_binary(s) ->
          {runs, current <> s, start, offset + byte_size(s)}

        _embed, {runs, current, start, offset} ->
          {[{start, current} | runs], "", offset + 1, offset + 1}
      end)

    _ = offset
    Enum.reverse([{start, current} | runs])
  end

  @doc "Add a labelled, foldable block (a finding) at the end of the document."
  def append_finding(%Doc{} = doc, title, text) when is_binary(title) and is_binary(text) do
    paragraphs =
      for line <- String.split(text, "\n"),
          do:
            XmlElementPrelim.new(
              "paragraph",
              if(line == "", do: [], else: [XmlTextPrelim.from(line)])
            )

    finding =
      XmlElementPrelim.new("finding", paragraphs, %{"title" => title, "collapsed" => false})

    doc |> Doc.get_xml_fragment(@field) |> XmlFragment.push(finding)
    :ok
  end

  defp task_items(doc),
    do:
      doc
      |> Doc.get_xml_fragment(@field)
      |> XmlFragment.query_selector_all("taskItem")
      |> Enum.to_list()

  defp checked?(item) do
    case XmlElement.get_attribute(item, "checked") do
      v when v in [true, "true"] -> true
      _ -> false
    end
  end

  @doc "Plain text of the document: one line per text block, formatting dropped."
  @spec to_text(Doc.t()) :: String.t()
  def to_text(%Doc{} = doc) do
    doc
    |> Doc.get_xml_fragment(@field)
    |> XmlFragment.children()
    |> Enum.flat_map(&blocks/1)
    |> Enum.join("\n")
  end

  @doc """
  Text for an agent to read: like `to_text/1`, but each labelled block
  (a finding, agent text) is introduced by its label, so the agent can tell
  who wrote what.
  """
  def to_labelled_text(%Doc{} = doc) do
    doc
    |> Doc.get_xml_fragment(@field)
    |> XmlFragment.children()
    |> Enum.flat_map(fn
      %XmlElement{} = el ->
        case {XmlElement.get_tag(el), XmlElement.get_attribute(el, "title")} do
          {"finding", title} when is_binary(title) and title != "" -> ["[#{title}]" | blocks(el)]
          _ -> blocks(el)
        end

      other ->
        blocks(other)
    end)
    |> Enum.join("\n")
  end

  # A text block (has XmlText children, or no children at all) is one line;
  # a container (list, blockquote…) contributes the lines of its blocks.
  defp blocks(%XmlText{} = text), do: [plain(text)]

  defp blocks(%XmlElement{} = element) do
    children = element |> XmlElement.children() |> Enum.to_list()

    if children == [] or Enum.any?(children, &match?(%XmlText{}, &1)) do
      [children |> Enum.map_join(&inline/1)]
    else
      Enum.flat_map(children, &blocks/1)
    end
  end

  defp blocks(_other), do: []

  defp inline(%XmlText{} = text), do: plain(text)
  defp inline(%XmlElement{} = element), do: element |> blocks() |> Enum.join(" ")
  defp inline(_other), do: ""

  defp plain(%XmlText{} = text) do
    text
    |> XmlText.to_delta()
    |> Enum.map_join(fn
      %{insert: s} when is_binary(s) -> s
      _embed -> ""
    end)
  end
end
