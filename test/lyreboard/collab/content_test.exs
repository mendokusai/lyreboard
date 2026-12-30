defmodule Lyreboard.Collab.ContentTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Lyreboard.Collab.Content

  defp doc_with(body) do
    doc = Yex.Doc.new()
    :ok = Content.seed(doc, body)
    doc
  end

  describe "seed/2 and to_text/1" do
    test "each line becomes a paragraph the editor understands" do
      doc = doc_with("first line\nsecond line")
      fragment = Yex.Doc.get_xml_fragment(doc, Content.field())

      assert Yex.XmlFragment.to_string(fragment) ==
               "<paragraph>first line</paragraph><paragraph>second line</paragraph>"
    end

    test "blank lines are kept as empty paragraphs" do
      assert doc_with("a\n\nb") |> Content.to_text() == "a\n\nb"
    end

    test "an empty body gives an empty document" do
      doc = doc_with("")
      assert Content.to_text(doc) == ""
      assert Yex.Doc.get_xml_fragment(doc, Content.field()) |> Yex.XmlFragment.length() == 0
    end

    test "text in nested blocks (e.g. list items) is extracted, one block per line" do
      doc = Yex.Doc.new()
      fragment = Yex.Doc.get_xml_fragment(doc, Content.field())

      Yex.XmlFragment.push(
        fragment,
        Yex.XmlElementPrelim.new("bulletList", [
          Yex.XmlElementPrelim.new("listItem", [
            Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from("eggs")])
          ]),
          Yex.XmlElementPrelim.new("listItem", [
            Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from("flour")])
          ])
        ])
      )

      Yex.XmlFragment.push(
        fragment,
        Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from("done")])
      )

      assert Content.to_text(doc) == "eggs\nflour\ndone"
    end

    test "formatting (bold, italic…) never leaks markup into the text" do
      doc = doc_with("hello ")

      [paragraph] =
        doc
        |> Yex.Doc.get_xml_fragment(Content.field())
        |> Yex.XmlFragment.children()
        |> Enum.to_list()

      {:ok, text} = Yex.XmlElement.fetch(paragraph, 0)
      Yex.XmlText.insert(text, 6, "world", %{"bold" => %{}})

      assert Content.to_text(doc) == "hello world"
    end

    test "seeding refuses a document that already has content" do
      doc = doc_with("existing")
      assert Content.seed(doc, "again") == {:error, :not_empty}
      assert Content.to_text(doc) == "existing"
    end

    property "any plain-text body survives the round trip unchanged" do
      line = string(:printable, max_length: 40) |> map(&String.replace(&1, ["\n", "\r"], ""))

      check all(lines <- list_of(line, max_length: 8)) do
        body = Enum.join(lines, "\n")
        assert body |> doc_with() |> Content.to_text() == body
      end
    end
  end
end
