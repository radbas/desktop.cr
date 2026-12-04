require "log"
require "./web_view"

module RadbasView
  # Files a dialog shows (`Window#open_dialog`, `Window#save_dialog`), e.g.
  # `FileFilter.new("Images", ["png", "jpg"])`. Extensions may start with a
  # dot, which is dropped, and otherwise only contain letters, digits, `_`,
  # `+` and `-`: they end up in GTK and Win32 patterns. Raises
  # `ArgumentError` otherwise.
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

  # Raised by `Window#open_dialog` / `Window#save_dialog` while one of them
  # is open, in any window: calls keep arriving during the dialog's event
  # loop, a second dialog would stack on top of the first (app modal on
  # macOS and Linux).
  class DialogOpen < Exception
  end

  # :nodoc:
  #
  # The window chrome around the `WebView`: title bar, moving and resizing,
  # placement, dialogs. Works on `WebView#window` (GtkWindow* / NSWindow* /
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
  #   drag              start moving the window (call while a mouse button is down)
  #   resize(edge)      start resizing from an edge (call while a mouse button is down)
  #   minimize, maximize, restore, maximized?
  #   open_url(url)     open a URL with the default app, raises on failure
  #   show_open_dialog(options, multiple, directory), show_save_dialog(options)
  #                     the dialogs behind `open_dialog` / `save_dialog`
  #   icon=(png)        window icon on X11 (the exe resource, app bundle or
  #                     .desktop file provide it elsewhere)
  #   placement         size, position and maximized state as an opaque string, nil if unknown
  #   placement=(str)   restore it, on the display it was saved on while that display
  #                     is there (`restored_frame`; Windows: SetWindowPlacement; Wayland
  #                     can't place windows)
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
    # NSWindow* / GtkWindow* / HWND
    @handle : Void*
    # one dialog at a time in the whole app, see `DialogOpen`
    @@dialog_open = false

    def initialize(@view : WebView)
      @handle = @view.window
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
    # Runs a nested event loop on the UI thread: call it from a sync handler
    # or a `WebView#dispatch` block, never from inside a web view callback.
    # Raises `DialogOpen` while another dialog is open, in any window.
    def open_dialog(*, title : String? = nil, default_path : String? = nil,
                    filters : Array(FileFilter) = [] of FileFilter,
                    multiple : Bool = false, directory : Bool = false) : Array(String)?
      modal_dialog { show_open_dialog(DialogOptions.new(title, default_path, filters), multiple, directory) }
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
      modal_dialog { show_save_dialog(DialogOptions.new(title, default_path, filters)) }
    end

    private def modal_dialog(&)
      raise DialogOpen.new("a dialog is already open") if @@dialog_open
      @@dialog_open = true
      begin
        yield
      ensure
        @@dialog_open = false
      end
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
