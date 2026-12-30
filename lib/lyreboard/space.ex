defmodule Lyreboard.Space do
  @moduledoc """
  Whose notes these are. Every note belongs to one space: the owner's, or one
  demo visitor's sandbox (`"demo:<visitor id>"`). Every way to read notes
  takes a space, so nothing can cross between them by accident.
  """

  @owner "owner"

  @type t :: String.t()

  def owner, do: @owner
  def owner?(space), do: space == @owner

  def demo(visitor_id) when is_binary(visitor_id) and visitor_id != "", do: "demo:" <> visitor_id

  @doc """
  A demo sandbox for a visitor at a network address: `demo:<addr>.<random>`,
  where `<addr>` is a keyed hash (the address itself is never stored). The
  demo budget counts per address, so a new cookie doesn't mean a new share.
  """
  def demo_for(ip, random) when is_binary(ip) and is_binary(random) do
    key = Application.get_env(:lyreboard, LyreboardWeb.Endpoint)[:secret_key_base] || "lyreboard"

    addr =
      :crypto.mac(:hmac, :sha256, key, ip) |> Base.encode16(case: :lower) |> binary_part(0, 12)

    demo(addr <> "." <> random)
  end

  @doc "Whose allowance a space spends from: its address for demo sandboxes."
  def visitor_scope("demo:" <> id = space) do
    case String.split(id, ".", parts: 2) do
      [addr, _random] when byte_size(addr) == 12 -> "addr:" <> addr
      _ -> space
    end
  end

  def visitor_scope(space), do: space
  def demo?("demo:" <> _), do: true
  def demo?(_), do: false

  @doc "A guest of one shared note (see `Lyreboard.Sharing`)."
  def guest?("share:" <> _), do: true
  def guest?(_), do: false

  @doc "Is this a space we recognise (owner, a demo sandbox, or a share guest)?"
  def valid?(@owner), do: true
  def valid?("demo:" <> id), do: id != ""
  def valid?("share:" <> id), do: match?({_, ""}, Integer.parse(id))
  def valid?(_), do: false

  @doc "The vocabulary a space types with: the owner's own, or the demo corpus."
  def vocabulary(@owner), do: :owner
  def vocabulary(_), do: :demo
end
