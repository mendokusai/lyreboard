defmodule LyreboardWeb.HolidaySeasonTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    previous = Application.get_env(:lyreboard, :holiday, :auto)
    on_exit(fn -> Application.put_env(:lyreboard, :holiday, previous) end)
  end

  test "in season the page tells the theme script to default to Holiday", %{conn: conn} do
    Application.put_env(:lyreboard, :holiday, :on)

    assert conn
           |> get(~p"/")
           |> html_response(200)
           |> LazyHTML.from_document()
           |> LazyHTML.query("html[data-season=holiday]")
           |> Enum.count() == 1
  end

  test "the picker offers Xmas cheer to the max only in season", %{conn: conn} do
    Application.put_env(:lyreboard, :holiday, :on)
    {:ok, view, _} = live(conn, ~p"/")

    assert has_element?(
             view,
             "[data-timber-choice=holiday]",
             "Xmas cheer to the max"
           )

    # the dates limit the theme but aren't part of its description
    refute has_element?(view, "[data-timber-choice=holiday]", "January")

    Application.put_env(:lyreboard, :holiday, :off)
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "[data-timber-choice=holiday]")
  end

  test "out of season it doesn't", %{conn: conn} do
    Application.put_env(:lyreboard, :holiday, :off)

    assert conn
           |> get(~p"/")
           |> html_response(200)
           |> LazyHTML.from_document()
           |> LazyHTML.query("html[data-season]")
           |> Enum.count() == 0
  end

  test "the welcome page asks for the default theme for the date; other pages don't", %{
    conn: conn
  } do
    front_door = fn path ->
      conn
      |> get(path)
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("html[data-front-door=true]")
      |> Enum.count()
    end

    assert front_door.(~p"/welcome") == 1
    assert front_door.(~p"/") == 0
  end
end
