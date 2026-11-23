require "log"
require "webview"

module RadbasView
  # Thin wrapper around the native window that webview creates
  # (HWND on Windows, GtkWindow* on Linux, NSWindow* on macOS).
  #
  # Every platform implements:
  #   background=(rgb)  window and web view background (+ caption/border on Windows 11).
  #                     Shown until the page first paints and around the web view's last
  #                     frame while a resize renders; match the page background
  #   frameless!        remove the native title bar, keep resizing
  #   drag              start moving the window (call while a mouse button is down)
  #   resize(edge)      start resizing from an edge (call while a mouse button is down)
  #   minimize, maximize, restore, maximized?
  #   open_url(url)     open a URL with the default app, raises on failure
  #   icon=(png)        window icon on X11 (the exe resource, app bundle or
  #                     .desktop file provide it elsewhere)
  #   placement         size, position and maximized state as an opaque string, nil if unknown
  #   placement=(str)   restore it
  #   hook_close        route close requests to `close_requested`, see `on_close_request`
  #   install_menu      application menu (macOS only)
  #   self.app_id=      set before the window exists (Linux only)
  #   self.alert        modal error dialog, works without a window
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

    Log = ::Log.for("window")

    getter? frameless = false
    # NSWindow* / GtkWindow* / HWND
    @handle : Void*
    # WKWebView* / WebKitWebView* / ICoreWebView2Controller*
    @browser : Void*
    @on_close_request : Proc(Nil)?

    def initialize(@view : Webview::Webview)
      @handle = @view.window
      @browser = @view.native_handle(Webview::NativeHandleKind::BROWSER_CONTROLLER)
    end

    def toggle_maximize
      maximized? ? restore : maximize
    end

    # Replaces the native close (close button, Alt+F4, Cmd+W, Cmd+Q, Dock "Quit")
    # with *block*, which has to quit via `Webview#terminate`. Call once.
    def on_close_request(&block : ->) : Nil
      @on_close_request = block
      hook_close
    end

    # :nodoc: called by the platform code on a close request
    def close_requested : Nil
      @on_close_request.try &.call
    rescue ex
      Log.error(exception: ex) { "close request failed, quitting" } rescue nil
      @view.terminate rescue nil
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
