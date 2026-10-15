require "webview"

# Thin wrapper around the native window that webview creates
# (HWND on Windows, GtkWindow* on Linux, NSWindow* on macOS).
#
# Every platform implements:
#   color=(rgb)       window/caption color (best effort, no-op where unsupported)
#   frameless!        remove the native title bar, keep resizing
#   drag              start moving the window (call while a mouse button is down)
#   resize(edge)      start resizing from an edge (call while a mouse button is down)
#   minimize, maximize, restore, maximized?
#   open_url(url)     open a URL with the default app, raises on failure
#
# All methods must be called on the UI thread (bound callbacks and
# `Webview#dispatch` blocks run there).
class NativeWindow
  alias RGB = {UInt8, UInt8, UInt8}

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

  PLATFORM = {% if flag?(:windows) %}"windows"{% elsif flag?(:darwin) %}"macos"{% else %}"linux"{% end %}

  getter? frameless = false
  @handle : Void*

  def initialize(@view : Webview::Webview)
    @handle = @view.window
  end

  def toggle_maximize
    maximized? ? restore : maximize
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
