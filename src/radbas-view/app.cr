require "json"
require "log"
require "webview"
require "./api"
require "./api_handler"
require "./app_dirs"
require "./app_info"
require "./app_log"
require "./native_window"
require "./page"
require "./ui_thread"
require "./handler/*"

module RadbasView
  # dev tools and debug logging only in non-release builds
  DEBUG = {{ !flag?(:release) }}

  # One window showing the page, with the built-in handlers (`fs/load_file`,
  # `window`, `shell/open_url`, `log`) registered.
  #
  # ```
  # app = RadbasView::App.new(RadbasView.app_info, RadbasView.embed_page)
  # app.handle("greet") { |payload| JSON::Any.new("hi #{payload}") }
  # app.run
  # ```
  class App
    alias Size = {Int32, Int32}
    alias StartHook = Proc(Api, NativeWindow, Nil)

    private record Route, name : String, handler : ApiRouter::Handler, async : Bool

    getter info : AppInfo

    @routes = [] of Route
    @start_hooks = [] of StartHook

    # - *size*: initial size of the page
    # - *min_size*: the user can't make the window smaller
    # - *frameless*: hide the native title bar, the page draws its own
    #   (see the `win` API in `@radbas/view`)
    # - *color*: window and web view background. Keep it in sync with the page
    #   background: it shows until the page first paints, and on a resize or
    #   maximize every web view briefly shows its last frame at the old size and
    #   fills the rest with this color.
    # - *icon*: PNG, the window icon on X11 (the exe resource, app bundle or
    #   .desktop file provide it elsewhere)
    # - *debug*: dev tools (F12, right click → Inspect) and debug logging
    def initialize(@info : AppInfo, @page : Page, *,
                   @size : Size = {800, 600}, @min_size : Size = {640, 480},
                   @frameless : Bool = false, @color : NativeWindow::RGB = {255_u8, 255_u8, 255_u8},
                   @icon : Bytes? = nil, @debug : Bool = DEBUG)
    end

    # Registers *handler* for `call(name, payload)` in the page.
    #
    # - sync (default): runs on the UI thread and blocks it while running.
    #   Keep it short. Anything touching the view or `NativeWindow` must be sync.
    # - async: runs on a worker thread, the UI stays responsive. Must not touch
    #   the view or `NativeWindow`; use `Api#publish` for side effects.
    #
    # Raise `ApiError` for expected failures, its message reaches JS.
    def handle(name : String, handler : ApiRouter::Handler, async : Bool = false) : self
      @routes << Route.new(name, handler, async)
      self
    end

    # :ditto:
    def handle(name : String, async : Bool = false, &block : JSON::Any -> JSON::Any) : self
      handle(name, block, async)
    end

    # Runs *block* on the UI thread once the window exists, before the page
    # loads. Handlers that need the window can be registered here with
    # `Api#register_handler`.
    #
    # `run` blocks the main thread inside C, so plain `spawn` does not run while
    # the window is open. Background work needs its own execution context:
    #
    # ```
    # app.on_start do |api|
    #   Fiber::ExecutionContext::Isolated.new("clock") do
    #     loop do
    #       sleep 1.second
    #       api.publish("time", Time.utc.to_s("%H:%M:%S")) # thread safe, no-op after quit
    #     end
    #   end
    # end
    # ```
    def on_start(&block : Api, NativeWindow -> Nil) : self
      @start_hooks << block
      self
    end

    # Opens the window and blocks until the app quits. If startup fails, the
    # error is logged and shown in a native dialog, and the process exits with 1.
    def run : Nil
      # first, the log file and window placement are opened on this thread too
      RadbasView.ui_thread = Thread.current
      log_file = AppLog.setup(state_dir, @debug)
      Log.info { "#{@info.name} #{@info.version} starting" }

      begin
        open_window
        Log.info { "quit" }
      rescue ex
        fail(ex, log_file)
      end
    end

    # Logs and the window placement, see `AppDirs.state`.
    def state_dir : Path
      AppDirs.state(@info.id)
    end

    private def open_window : Nil
      NativeWindow.app_id = @info.id

      min_width, min_height = @min_size
      Webview.with_window(min_width, min_height, Webview::SizeHints::MIN, @info.name, @debug) do |view|
        window = NativeWindow.new(view)
        # before `view.size`, which already draws a frame on macOS
        window.background = @color

        # MIN only sets a lower bound, on macOS the window starts at 0x0 without a real size
        width, height = @size
        view.size(width, height, Webview::SizeHints::NONE)

        # after any `view.size`, macOS resets the window style there
        window.frameless! if @frameless
        @icon.try { |icon| window.icon = icon }
        window.install_menu(@info.name)

        placement = state_dir / "window"
        window.restore_placement(placement)

        # also for the close button, Alt+F4, Cmd+Q: the placement has to be
        # saved while the window still exists
        quitting = false
        quit = -> do
          # webview's teardown closes the window once more
          unless quitting
            quitting = true
            window.save_placement(placement)
            view.terminate
          end
        end
        window.on_close_request(&quit)

        api = Api.new(view)
        api.register_handler("fs/load_file", FileHandler.new(@page.files))
        # sync: they run on the UI thread, required for anything touching the window
        api.register_handler("window", WindowHandler.new(window, quit))
        api.register_handler("shell/open_url", ShellHandler.new(window))
        api.register_handler("log", LogHandler.new)
        @routes.each { |route| api.register_handler(route.name, route.handler, route.async) }
        @start_hooks.each(&.call(api, window))

        # `__debug` lets the page keep its dev tools shortcuts, `__radbasView`
        # lets `@radbas/view` warn about a version mismatch
        view.init("window.__debug = #{@debug}; window.__radbasView = #{VERSION.to_json};")
        view.html = @page.html
        view.run
        api.close
      end
    end

    private def fail(ex : Exception, log_file : Path?) : NoReturn
      Log.fatal(exception: ex) { "failed" } rescue nil
      message = ex.message || ex.class.name
      {% if flag?(:windows) %}
        # webview can't tell, it fails to create the window
        message += "\n\nIs the Microsoft Edge WebView2 Runtime installed?" if ex.is_a?(Webview::Error)
      {% end %}
      message += "\n\nLog: #{log_file}" if log_file
      NativeWindow.alert("#{@info.name} failed to start", message) rescue nil
      exit 1
    end
  end
end
