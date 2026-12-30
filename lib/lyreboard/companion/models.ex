defmodule Lyreboard.Companion.Models do
  @moduledoc """
  Model Refs (`"provider:model"`, e.g. `"anthropic:claude-haiku-5-5"`) let each
  Agent Template name its model in one place, so models can be swapped per
  agent without code changes elsewhere.
  """

  alias Lyreboard.Companion.Anthropic

  @providers %{"anthropic" => :anthropic}

  @spec resolve(String.t()) :: {:ok, {module(), String.t()}} | {:error, term()}
  def resolve(ref) when is_binary(ref) do
    case String.split(ref, ":", parts: 2) do
      [name, model] when model != "" ->
        case Map.fetch(@providers, name) do
          {:ok, key} -> {:ok, {provider(key), model}}
          :error -> {:error, {:unknown_provider, name}}
        end

      _ ->
        {:error, :invalid_model_ref}
    end
  end

  @doc "Config passed to the provider for a model ref (credentials live in runtime config)."
  def config("anthropic:" <> _), do: Anthropic.config()
  def config(_), do: []

  @doc "The module implementing a provider (overridable in config, e.g. a mock in tests)."
  def provider(:anthropic) do
    :lyreboard
    |> Application.get_env(:providers, [])
    |> Keyword.get(:anthropic, Anthropic)
  end
end
