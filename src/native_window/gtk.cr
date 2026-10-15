# webview already links gtk/webkit via pkg-config, these are only declarations
@[Link("gtk-3")]
@[Link("gdk-3")]
@[Link("glib-2.0")]
lib LibGtk
  alias Gboolean = LibC::Int

  struct GError
    domain : UInt32
    code : Int32
    message : LibC::Char*
  end

  BUTTON_PRIMARY = 1

  # GdkWindowEdge
  enum WindowEdge
    NorthWest
    North
    NorthEast
    West
    East
    SouthWest
    South
    SouthEast
  end

  fun gtk_widget_show(widget : Void*)
  fun gtk_widget_hide(widget : Void*)
  fun gtk_widget_unrealize(widget : Void*)
  fun gtk_widget_get_display(widget : Void*) : Void*
  fun gtk_box_new(orientation : Int32, spacing : Int32) : Void*
  fun gtk_window_set_titlebar(window : Void*, titlebar : Void*)
  fun gtk_window_iconify(window : Void*)
  fun gtk_window_maximize(window : Void*)
  fun gtk_window_unmaximize(window : Void*)
  fun gtk_window_is_maximized(window : Void*) : Gboolean
  fun gtk_window_begin_move_drag(window : Void*, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)
  fun gtk_window_begin_resize_drag(window : Void*, edge : WindowEdge, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)
  fun gtk_get_current_event_time : UInt32
  fun gtk_show_uri_on_window(parent : Void*, uri : LibC::Char*, timestamp : UInt32, error : GError**) : Gboolean

  fun gdk_display_get_default_seat(display : Void*) : Void*
  fun gdk_seat_get_pointer(seat : Void*) : Void*
  fun gdk_device_get_position(device : Void*, screen : Void**, x : Int32*, y : Int32*)

  fun g_error_free(error : GError*)
end

class NativeWindow
  def color=(rgb : RGB)
    # would need a CSS provider; the page paints the background anyway
  end

  # Replaces the title bar with an empty widget that is never shown. GTK
  # keeps drawing its client side decorations (shadow, rounded corners,
  # resize borders) but no title bar.
  def frameless!
    return if @frameless
    @frameless = true

    # webview already showed the window, the titlebar can only be set
    # while it is unrealized
    LibGtk.gtk_widget_hide(@handle)
    LibGtk.gtk_widget_unrealize(@handle)
    LibGtk.gtk_window_set_titlebar(@handle, LibGtk.gtk_box_new(0, 0))
    LibGtk.gtk_widget_show(@handle)
  end

  # The window manager grabs the pointer, the webview never receives the
  # button release. WebKit keeps the button pressed until the next click and
  # fires no `pointerdown` in between, so start drag/resize from mouse events.
  def drag
    x, y = pointer_position
    LibGtk.gtk_window_begin_move_drag(@handle, LibGtk::BUTTON_PRIMARY, x, y, LibGtk.gtk_get_current_event_time)
  end

  def resize(edge : Edge)
    gtk_edge = case edge
               in .n?  then LibGtk::WindowEdge::North
               in .s?  then LibGtk::WindowEdge::South
               in .e?  then LibGtk::WindowEdge::East
               in .w?  then LibGtk::WindowEdge::West
               in .ne? then LibGtk::WindowEdge::NorthEast
               in .nw? then LibGtk::WindowEdge::NorthWest
               in .se? then LibGtk::WindowEdge::SouthEast
               in .sw? then LibGtk::WindowEdge::SouthWest
               end
    x, y = pointer_position
    LibGtk.gtk_window_begin_resize_drag(@handle, gtk_edge, LibGtk::BUTTON_PRIMARY, x, y, LibGtk.gtk_get_current_event_time)
  end

  def minimize
    LibGtk.gtk_window_iconify(@handle)
  end

  def maximize
    LibGtk.gtk_window_maximize(@handle)
  end

  def restore
    LibGtk.gtk_window_unmaximize(@handle)
  end

  def maximized? : Bool
    LibGtk.gtk_window_is_maximized(@handle) != 0
  end

  def open_url(url : String)
    return if LibGtk.gtk_show_uri_on_window(@handle, url, LibGtk.gtk_get_current_event_time, out error) != 0

    message = String.new(error.value.message)
    LibGtk.g_error_free(error)
    raise "could not open '#{url}': #{message}"
  end

  # root coordinates are ignored on Wayland, which uses the implicit grab
  private def pointer_position : {Int32, Int32}
    seat = LibGtk.gdk_display_get_default_seat(LibGtk.gtk_widget_get_display(@handle))
    device = LibGtk.gdk_seat_get_pointer(seat)
    LibGtk.gdk_device_get_position(device, nil, out x, out y)
    {x, y}
  end
end
