defmodule Lyreboard.Companion.VocabularyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Lyreboard.Companion.Vocabulary

  @notes [
    "The superb lyrebird mimics chainsaws.",
    "The superb lyrebird sings at dawn.",
    "Lyrebirds live in Tasmania. The superb fairywren too."
  ]

  setup do
    %{vocab: Vocabulary.build(@notes)}
  end

  describe "completing the word being typed" do
    test "finishes a partial word with my most frequent match", %{vocab: v} do
      assert Vocabulary.suggest(v, "I saw a lyre") == "bird"
    end

    test "keeps my capitalisation of what I've typed", %{vocab: v} do
      assert Vocabulary.suggest(v, "Lyre") == "bird"
      assert Vocabulary.suggest(v, "the sup") == "erb"
    end

    test "uses the previous word to pick between candidates", %{vocab: v} do
      # 'superb lyrebird' (x2) beats 'lyrebirds' after 'superb'
      assert Vocabulary.suggest(v, "a superb lyr") == "ebird"
    end

    test "suggests nothing for very short fragments (too noisy)", %{vocab: v} do
      assert Vocabulary.suggest(v, "l") == nil
    end

    test "suggests nothing when no word of mine starts that way", %{vocab: v} do
      assert Vocabulary.suggest(v, "zebr") == nil
    end

    test "doesn't 'complete' a word that is already whole and has no longer form", %{vocab: v} do
      assert Vocabulary.suggest(v, "dawn") == nil
    end
  end

  describe "suggesting the next word" do
    test "after a space, suggests what I usually write next", %{vocab: v} do
      assert Vocabulary.suggest(v, "The superb ") == "lyrebird"
    end

    test "nothing after a space when I have no habit to go on", %{vocab: v} do
      assert Vocabulary.suggest(v, "chainsaws. ") == nil
    end
  end

  test "top_words lists my most used words first (ties alphabetical), in my usual form",
       %{vocab: v} do
    # "superb" and "the" both appear 3 times; "lyrebird" twice.
    assert Vocabulary.top_words(v, 3) == ["superb", "The", "lyrebird"]
  end

  test "top_words can require a word be used more than once (a one-off typo isn't 'mine')" do
    v = Vocabulary.build(["kubectl kubectl wierd"])
    assert Vocabulary.top_words(v, 10, min_count: 2) == ["kubectl"]
  end

  test "snake_case names are one word, and complete as one" do
    v = Vocabulary.build(["call handle_info here, then handle_info again"])
    assert Vocabulary.suggest(v, "then handle_i") == "nfo"
  end

  test "an empty vocabulary suggests nothing" do
    assert Vocabulary.suggest(Vocabulary.build([]), "lyre") == nil
  end

  property "a completion always extends the fragment into a word I've actually written" do
    words = ~w(lyrebird lyrebirds superb sings mimics tasmania dawn fairywren chainsaws)

    check all(
            corpus <- list_of(member_of(words), min_length: 1, max_length: 30),
            word <- member_of(corpus),
            cut <- integer(2..String.length(word))
          ) do
      vocab = Vocabulary.build([Enum.join(corpus, " ")])
      fragment = String.slice(word, 0, cut)

      case Vocabulary.suggest(vocab, fragment) do
        nil -> assert fragment in corpus
        completion -> assert (fragment <> completion) in corpus
      end
    end
  end
end
