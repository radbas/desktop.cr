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
  #   disable_zoom      switch off the web view's own page zoom (keys, Ctrl + wheel, pinch)
  #   drag              start moving the window (call while a mouse button is down)
  #   resize(edge)      start resizing from an edge (call while a mouse button is down)
  #   minimize, maximize, restore, maximized?
  #   open_url(url)     open a URL with the default app, raises on failure
  #   show_open_dialog(options, multiple, directory), show_save_dialog(options)
  #                     the dialogs behind `open_dialog` / `save_dialog`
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

    # Files a dialog shows, e.g. `FileFilter.new("Images", ["png", "jpg"])`.
    # Extensions may start with a dot, which is dropped, and otherwise only
    # contain letters, digits, `_`, `+` and `-`: they end up in GTK and Win32
    # patterns. Raises `ArgumentError` otherwise.
    struct FileFilter
      EXTENSION = /\A[A-Za-z0-9_+\-]+\z/

      getter name : String
      getter extensions : Array(String)

      def initialize(@name : String, extensions : Enumerable(String))
        @extensions = extensions.map(&.lchop('.')).to_a
        raise ArgumentError.new("filter '#{name}' needs extensions") if @extensions.empty?
        @extensions.each do |ext|
          raise ArgumentError.new("filter '#{name}': invalid extension '#{ext}'") unless ext.matches?(EXTENSION)
        end
      end
    end

    # :nodoc: what both dialogs share, see `open_dialog`
    record DialogOptions, title : String?, default_path : String?, filters : Array(FileFilter) do
      # {directory to start in, file name to suggest}
      def start : {String?, String?}
        path = Path[default_path.presence || return {nil, nil}].expand(home: true)
        return {path.to_s, nil} if Dir.exists?(path)

        parent = path.parent
        {Dir.exists?(parent) ? parent.to_s : nil, path.basename.presence}
      end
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

    # Native file picker, modal to the window, returns the chosen paths or
    # nil when cancelled.
    #
    # - *default_path*: a directory to start in, or a file to start next to
    # - *filters*: only show matching files (macOS has no filter menu, it
    #   allows the extensions of all filters)
    # - *multiple*: allow choosing several
    # - *directory*: choose folders instead of files
    #
    # Runs a nested event loop: call it from a deferred handler
    # (`HandlerMode::Deferred`), never from a sync one.
    def open_dialog(*, title : String? = nil, default_path : String? = nil,
                    filters : Array(FileFilter) = [] of FileFilter,
                    multiple : Bool = false, directory : Bool = false) : Array(String)?
      show_open_dialog(DialogOptions.new(title, default_path, filters), multiple, directory)
    end

    # Native save dialog, modal to the window, returns the chosen path or
    # nil when cancelled. Asks before overwriting an existing file.
    #
    # - *default_path*: a directory to start in, or a file: start next to it
    #   and suggest its name
    # - *filters*: as in `open_dialog`
    #
    # Runs a nested event loop, see `open_dialog`.
    def save_dialog(*, title : String? = nil, default_path : String? = nil,
                    filters : Array(FileFilter) = [] of FileFilter) : String?
      show_save_dialog(DialogOptions.new(title, default_path, filters))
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
