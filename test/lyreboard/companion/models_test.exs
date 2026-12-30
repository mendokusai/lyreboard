defmodule Lyreboard.Companion.ModelsTest do
  use ExUnit.Case, async: true

  alias Lyreboard.Companion.Models

  test "resolves a model ref to its provider and model id" do
    assert {:ok, {provider, "claude-haiku-5-5"}} = Models.resolve("anthropic:claude-haiku-5-5")
    assert provider == Models.provider(:anthropic)
  end

  test "unknown providers are refused" do
    assert {:error, {:unknown_provider, "openrouter"}} = Models.resolve("openrouter:google/gemma")
    assert {:error, :invalid_model_ref} = Models.resolve("claude-haiku-5-5")
  end
end
