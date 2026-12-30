defmodule Lyreboard.WorkOS do
  @moduledoc """
  WorkOS AuthKit, over plain HTTP (Req): the owner signs in on AuthKit's hosted
  page; we exchange the returned code for the user and check their email
  against the owner allowlist (`LYREBOARD_OWNER_EMAILS`, never committed).

  Docs: user_management/authorize and user_management/authenticate.
  """

  @api "https://api.workos.com"

  def configured? do
    c = config()
    present?(c[:client_id]) and present?(c[:api_key]) and owner_emails() != []
  end

  @doc "Where to send the browser to sign in."
  def authorize_url(redirect_uri, state) do
    query =
      URI.encode_query(%{
        "client_id" => config()[:client_id],
        "redirect_uri" => redirect_uri,
        "response_type" => "code",
        "provider" => "authkit",
        "state" => state
      })

    @api <> "/user_management/authorize?" <> query
  end

  @doc "Exchange the code from the callback for the signed-in user."
  @spec authenticate(String.t()) :: {:ok, %{id: String.t(), email: String.t()}} | {:error, term()}
  def authenticate(code) when is_binary(code) do
    c = config()

    [
      url: @api <> "/user_management/authenticate",
      json: %{
        client_id: c[:client_id],
        client_secret: c[:api_key],
        grant_type: "authorization_code",
        code: code
      },
      receive_timeout: 15_000,
      retry: false
    ]
    |> Keyword.merge(c[:req_options] || [])
    |> Req.post()
    |> case do
      # Only a verified email counts (in case verification is ever switched off).
      {:ok,
       %Req.Response{
         status: 200,
         body: %{"user" => %{"id" => id, "email" => email, "email_verified" => true}}
       }} ->
        {:ok, %{id: id, email: email}}

      {:ok, %Req.Response{status: 200}} ->
        {:error, :email_not_verified}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:workos, status}}

      {:error, exception} ->
        {:error, {:transport, Exception.message(exception)}}
    end
  end

  @doc "Is this email one of the owner's? (case-insensitive)"
  def owner?(email) when is_binary(email),
    do: String.downcase(String.trim(email)) in owner_emails()

  def owner?(_), do: false

  defp owner_emails do
    case config()[:owner_emails] do
      list when is_list(list) -> Enum.map(list, &(&1 |> String.trim() |> String.downcase()))
      _ -> []
    end
    |> Enum.reject(&(&1 == ""))
  end

  defp config, do: Application.get_env(:lyreboard, __MODULE__, [])
  defp present?(v), do: is_binary(v) and v != ""
end
