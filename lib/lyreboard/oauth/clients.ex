defmodule Lyreboard.OAuth.Clients do
  @moduledoc """
  OAuth clients (RFC 7591 dynamic registration). Registration is open and
  unauthenticated, so it stores nothing: the client_id is a signed token
  holding the client's name and redirect URIs. Redirect URIs must be https,
  or http on loopback (native apps like Claude Code).
  """
  @salt "oauth client"
  @max_uris 5
  @max_len 500

  @doc "Register a client from RFC 7591 metadata."
  def register(params) when is_map(params) do
    uris = params["redirect_uris"]
    name = params["client_name"] |> to_string() |> String.trim() |> String.slice(0, 80)

    cond do
      not is_list(uris) or uris == [] or length(uris) > @max_uris ->
        {:error, "invalid_redirect_uri", "Give between 1 and #{@max_uris} redirect_uris."}

      not Enum.all?(uris, &valid_redirect?/1) ->
        {:error, "invalid_redirect_uri",
         "Redirect URIs must be https, or http on localhost, with no fragment."}

      auth_method(params) != "none" ->
        {:error, "invalid_client_metadata",
         "Only public clients (token_endpoint_auth_method none) are supported."}

      true ->
        client = %{"n" => if(name == "", do: "An agent", else: name), "r" => uris}
        {:ok, Phoenix.Token.sign(LyreboardWeb.Endpoint, @salt, client), client_view(client)}
    end
  end

  def register(_), do: {:error, "invalid_client_metadata", "Expected a JSON object."}

  @doc "Look up a client by its id."
  def fetch(client_id) when is_binary(client_id) do
    case Phoenix.Token.verify(LyreboardWeb.Endpoint, @salt, client_id, max_age: :infinity) do
      {:ok, client} -> {:ok, client_view(client)}
      _ -> :error
    end
  end

  def fetch(_), do: :error

  @doc """
  Does `uri` match one of the client's redirect URIs? Exactly, except that a
  loopback URI may use any port (RFC 8252 §7.3: native apps pick a free one).
  """
  def redirect_allowed?(%{redirect_uris: registered}, uri) when is_binary(uri) do
    Enum.any?(registered, fn r -> r == uri or loopback_match?(r, uri) end)
  end

  def redirect_allowed?(_, _), do: false

  defp loopback_match?(a, b) do
    with %URI{scheme: "http", host: h} = ua <- URI.parse(a),
         %URI{scheme: "http", host: ^h} = ub <- URI.parse(b),
         true <- loopback?(h) do
      %{ua | port: nil, authority: nil} |> URI.to_string() ==
        %{ub | port: nil, authority: nil} |> URI.to_string()
    else
      _ -> false
    end
  end

  defp valid_redirect?(uri) when is_binary(uri) and byte_size(uri) <= @max_len do
    case URI.new(uri) do
      {:ok, %URI{scheme: "https", host: h, fragment: nil, userinfo: nil}}
      when is_binary(h) and h != "" ->
        true

      {:ok, %URI{scheme: "http", host: h, fragment: nil, userinfo: nil}} ->
        loopback?(h)

      _ ->
        false
    end
  end

  defp valid_redirect?(_), do: false

  defp loopback?(h), do: h in ["localhost", "127.0.0.1", "::1", "[::1]"]

  defp auth_method(params), do: params["token_endpoint_auth_method"] || "none"

  defp client_view(%{"n" => n, "r" => r}), do: %{name: n, redirect_uris: r}
end
