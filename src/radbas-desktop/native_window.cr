require "log"
require "./web_view"

module Radbas::Desktop
  # :nodoc:
  #
  # The window chrome around the `WebView`: title bar, moving and resizing,
  # placement. Works on `WebView#window` (GtkWindow* / NSWindow* /
  # HWND) only, everything inside it (the browser, its background and zoom,
  # close requests from the OS) belongs to `WebView`.
  #
  # Every platform implements:
  #   initialize(view)  `previous_def`, then hooks into the native window
  #                     (state tracking, subclass, AppKit's zoom)
  #   background=(rgb)  window background (+ caption/border on Windows 11), then
  #                     `WebView#background=`. Shown until the page first paints and
  #                     around the web view's last frame while a resize renders;
  #                     match the page background
  #   frameless!        remove the native title bar, keep resizing
  #   fixed_size!       no resizing and no maximizing by the user or the OS (snapping,
  #                     shortcuts); a frameless window also loses its native buttons.
  #                     Either order with `frameless!`, both before `placement=`
  #   on_top!           stay above other apps' windows
  #   first_mouse=(b)   whether the first click on an inactive window also reaches the
  #                     page (macOS; always so elsewhere), true by default
  #   drag              start moving the window (call while a mouse button is down)
  #   resize(edge)      start resizing from an edge (call while a mouse button is down),
  #                     nothing on a fixed-size window
  #   minimize, maximize, restore, maximized?   (`maximize`: nothing on a fixed-size window)
  #   icon=(png)        window icon on X11 (the exe resource, app bundle or
  #                     .desktop file provide it elsewhere)
  #   placement         size, position and maximized state as an opaque string, nil if unknown
  #   center_on(near)   center the hidden window on the display *near* (a `NativeWindow`)
  #                     is on, without one where the OS puts new windows (Windows: where
  #                     it created it, macOS: the main screen; Linux leaves it to the
  #                     window manager). After the frame changes, before `placement=`
  #   placement=(str)   restore it, on the display it was saved on while that display
  #                     is there (`restored_frame`; Windows: SetWindowPlacement; Wayland
  #                     can't place windows). A fixed-size window keeps its size and
  #                     only gets its position back, never maximized
  #   self.install_menu(app_name)  application menu, once (macOS only, a no-op elsewhere)
  #   self.app_id=(id)  set before the window exists (Linux only, a no-op elsewhere)
  #   self.alert(title, message)  modal error dialog, works without a window
  #
  # All methods must be called on the UI thread (sync handlers and
  # `WebView#dispatch` blocks run there).
  class NativeWindow
    enum Edge
      N
      S
      E
      W
      NE
      NW
      SE
      SW
    end

    # :nodoc: a rectangle in the platform's screen coordinates (points on
    # macOS, y up; root window pixels on X11), see `restored_frame`
    record Rect, x : Float64, y : Float64, width : Float64, height : Float64 do
      def contains?(px : Float64, py : Float64) : Bool
        x <= px < x + width && y <= py < y + height
      end

      def overlaps?(other : Rect) : Bool
        x < other.x + other.width && other.x < x + width &&
          y < other.y + other.height && other.y < y + height
      end
    end

    # :nodoc: Where a saved *frame* goes back to, nil to let the OS place the
    # window. *displays* are `{bounds, work area}` of the displays there are
    # now. The display the frame was saved on (*display*, its work area then)
    # is the one that contains that work area's center; without one (an
    # older placement), any display. The frame comes back where it was if it
    # overlaps that display's work area, no larger than the work area.
    def self.restored_frame(frame : Rect, display : Rect?, displays : Enumerable({Rect, Rect})) : Rect?
      work_area = if display
                    center_x, center_y = display.x + display.width / 2, display.y + display.height / 2
                    displays.find { |bounds, _| bounds.contains?(center_x, center_y) }.try(&.[1])
                  else
                    displays.find { |_, area| area.overlaps?(frame) }.try(&.[1])
                  end
      return unless work_area && work_area.overlaps?(frame)
      frame.copy_with(width: Math.min(frame.width, work_area.width), height: Math.min(frame.height, work_area.height))
    end

    PLATFORM = {% if flag?(:windows) %}"windows"{% elsif flag?(:darwin) %}"macos"{% else %}"linux"{% end %}

    Log = ::Log.for("window")

    getter? frameless = false
    getter? fixed_size = false
    getter? on_top = false
    getter? first_mouse = true
    # NSWindow* / GtkWindow* / HWND, see `Window#native_handle`
    getter handle : Void*

    def initialize(@view : WebView)
      @handle = @view.window
    end

    def toggle_maximize
      maximized? ? restore : maximize
    end

    def restore_placement(path : Path) : Nil
      self.placement = File.read(path).strip if File.exists?(path)
    rescue ex
      Log.warn(exception: ex) { "can't restore window placement from #{path}" }
    end

    def save_placement(path : Path) : Nil
      value = placement || return
      Dir.mkdir_p(path.parent)
      File.write(path, value)
    rescue ex
      Log.warn(exception: ex) { "can't save window placement to #{path}" }
    end
  end
end

{% if flag?(:windows) %}
  require "./native_window/win32"
{% elsif flag?(:darwin) %}
  require "./native_window/cocoa"
{% elsif flag?(:linux) %}
  require "./native_window/gtk"
{% else %}
  {% raise "NativeWindow: unsupported platform" %}
{% end %}
