require "../app"

module Radbas::Desktop
  # Native file dialogs, modal to a window. A plugin: require it and register
  # its handler for `dialog` in `@radbas/desktop` (`@radbas/desktop/dialog`).
  #
  # ```
  # require "radbas-desktop/plugins/dialog"
  #
  # app.use(Radbas::Desktop::Dialog::Handler.new)
  # app.handle("import", Nil) do |_, call|
  #   csv = Radbas::Desktop::Dialog::FileFilter.new("CSV", ["csv"])
  #   Radbas::Desktop::Dialog.open(call.window, title: "Import", filters: [csv]) # works without the handler too
  # end
  # ```
  #
  # One dialog at a time in the whole app: calls and `publish` keep arriving
  # during a dialog's event loop, and a second dialog would stack on top of the
  # first (app modal on macOS and Linux), so it raises `AlreadyOpen`.
  module Dialog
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

    # Raised by `Dialog.open` / `Dialog.save` while another dialog is open, in
    # any window.
    class AlreadyOpen < Exception
    end

    # :nodoc: what both dialogs share
    record Options, title : String?, default_path : String?, filters : Array(FileFilter) do
      # {directory to start in, file name to suggest}
      def start : {String?, String?}
        path = Path[default_path.presence || return {nil, nil}].expand(home: true)
        return {path.to_s, nil} if Dir.exists?(path)

        parent = path.parent
        {Dir.exists?(parent) ? parent.to_s : nil, path.basename.presence}
      end
    end

    @@open = false

    # Native file picker, modal to *window*, returns the chosen paths or nil
    # when cancelled.
    #
    # - *default_path*: a directory to start in, or a file to start next to
    #   (`~` is expanded)
    # - *filters*: only show matching files (macOS has no filter menu, it
    #   allows the extensions of all filters)
    # - *multiple*: allow choosing several
    # - *directory*: choose folders instead of files
    #
    # Runs a nested event loop on the UI thread: call it from a sync handler
    # or an `App#dispatch` block. Raises `AlreadyOpen` while another dialog is
    # open.
    def self.open(window : Window, *, title : String? = nil, default_path : String? = nil,
                  filters : Array(FileFilter) = [] of FileFilter,
                  multiple : Bool = false, directory : Bool = false) : Array(String)?
      modal(window) { |handle| show_open(handle, Options.new(title, default_path, filters), multiple, directory) }
    end

    # Native save dialog, modal to *window*, returns the chosen path or nil
    # when cancelled. Asks before overwriting an existing file.
    #
    # - *default_path*: a directory to start in, or a file: start next to it
    #   and suggest its name
    # - *filters*: as in `open`
    #
    # Runs a nested event loop, see `open`.
    def self.save(window : Window, *, title : String? = nil, default_path : String? = nil,
                  filters : Array(FileFilter) = [] of FileFilter) : String?
      modal(window) { |handle| show_save(handle, Options.new(title, default_path, filters)) }
    end

    private def self.modal(window : Window, &)
      raise AlreadyOpen.new("a dialog is already open") if @@open
      handle = window.native_handle
      @@open = true
      begin
        yield handle
      ensure
        @@open = false
      end
    end
  end
end

require "./dialog/handler"

{% if flag?(:windows) %}
  require "./dialog/win32"
{% elsif flag?(:darwin) %}
  require "./dialog/cocoa"
{% elsif flag?(:linux) %}
  require "./dialog/gtk"
{% else %}
  {% raise "Dialog: unsupported platform" %}
{% end %}
