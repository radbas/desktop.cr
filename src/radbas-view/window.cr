require "log"
require "./api"
require "./close_prompt"
require "./native_window"
require "./ui_thread"
require "./web_view"

module RadbasView
  # One window of the app, with its page: opened by `App#open_window` (the
  # main window by `App#run`, labelled `App::MAIN`), or by the page with
  # `windows.open()`. Handlers get the window that called them as
  # `Call#window`.
  #
  # ```
  # app.handle("import", Nil) do |_, call|
  #   paths = call.window.open_dialog(title: "Import") # modal to the calling window
  #   call.window.publish("imported", paths)           # to this window's page only
  # end
  # ```
  class Window
    # What a label may contain: it names the window's placement file.
    LABEL = /\A[A-Za-z0-9_-]+\z/

    Log = ::Log.for("app")

    # Unique among the open windows, see `App#window`.
    getter label : String
    getter title : String
    # The window chrome: maximize, minimize, dialogs, placement.
    getter native : NativeWindow
    # The window this one stays above, nil for a top-level window.
    getter owner : Window?

    protected getter view : WebView
    protected getter api : Api
    protected property close_prompt : ClosePrompt?

    @children = [] of Window

    def self.valid_label?(label : String) : Bool
      label.matches?(LABEL)
    end

    protected def initialize(@label : String, @title : String, @view : WebView, @native : NativeWindow,
                             router : ApiRouter, workers : Api::Workers, @owner : Window?, @placement_file : Path)
      @api = Api.new(@view, router, workers)
      @api.window = self
      @owner.try &.children_add(self)
    end

    # Whether the window is gone; a closed window does nothing any more.
    def closed? : Bool
      @view.closed?
    end

    # The windows that have this one as their owner, closed with it.
    def children : Array(Window)
      @children.dup
    end

    # Calls `__message(topic, payload)` in this window's page (`onTopic` in
    # `@radbas/view`), after the replies and messages sent to it before.
    # Safe to call from any thread, does nothing once the window is closed.
    # `App#publish` sends to every window.
    def publish(topic : String, payload) : Nil
      @api.publish(topic, payload)
    end

    # Native file picker, modal to this window, see `NativeWindow#open_dialog`.
    # UI thread (a sync handler).
    def open_dialog(*, title : String? = nil, default_path : String? = nil,
                    filters : Array(NativeWindow::FileFilter) = [] of NativeWindow::FileFilter,
                    multiple : Bool = false, directory : Bool = false) : Array(String)?
      @native.open_dialog(title: title, default_path: default_path, filters: filters, multiple: multiple,
        directory: directory)
    end

    # Native save dialog, modal to this window, see `NativeWindow#save_dialog`.
    # UI thread (a sync handler).
    def save_dialog(*, title : String? = nil, default_path : String? = nil,
                    filters : Array(NativeWindow::FileFilter) = [] of NativeWindow::FileFilter) : String?
      @native.save_dialog(title: title, default_path: default_path, filters: filters)
    end

    # Brings the window to the front and gives it the keyboard focus. Safe
    # to call from any thread.
    def focus : Nil
      on_ui_thread { @view.focus unless closed? }
    end

    # Like the window's close button: with `confirm_close`, the page is asked
    # first (`onCloseRequest`), otherwise the window closes. Safe to call
    # from any thread.
    def request_close : Nil
      on_ui_thread { @view.request_close }
    end

    # Closes the window without asking its page, and the windows it owns
    # before it. Its placement is saved for the next time a window with this
    # label opens. Safe to call from any thread.
    def close : Nil
      on_ui_thread { close_now }
    end

    # UI thread
    protected def close_now : Nil
      return if closed?
      @children.dup.each(&.close_now)
      @native.save_placement(@placement_file)
      @api.close
      # ends in `WebView#on_closed`, see `App`
      @view.close
    end

    # The native window is gone: however it was closed, nothing goes to the
    # page any more. UI thread.
    protected def closed : Nil
      @api.close
      @owner.try &.children_delete(self)
    end

    protected def children_add(window : Window) : Nil
      @children << window
    end

    protected def children_delete(window : Window) : Nil
      @children.delete(window)
    end

    private def on_ui_thread(&block : ->) : Nil
      if Thread.current.same?(RadbasView.ui_thread)
        block.call
      else
        @view.dispatch(&block)
      end
    end
  end
end
