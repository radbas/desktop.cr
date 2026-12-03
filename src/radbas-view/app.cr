require "json"
require "log"
require "./api"
require "./api_error"
require "./app_dirs"
require "./app_info"
require "./app_log"
require "./close_prompt"
require "./native_window"
require "./page"
require "./ui_thread"
require "./web_view"
require "./handler/*"

module RadbasView
  # dev tools and debug logging only in non-release builds
  DEBUG = {{ !flag?(:release) }}

  # the window shows once the page has loaded, or after this if it doesn't
  # (see `WebView#show_when_ready`)
  SHOW_TIMEOUT = 3.seconds

  # environment variable with a URL to show instead of the embedded page,
  # debug builds only (see `App#run`)
  DEV_URL = "RADBAS_VIEW_DEV_URL"

  # One window showing the page, with the built-in handlers (`window`,
  # `shell/open_url`, `log`, `dialog/open`, `dialog/save`) registered.
  #
  # ```
  # app = RadbasView::App.new(RadbasView.app_info, RadbasView.embed_page)
  # app.handle("greet", String) { |name| "hi #{name}" }
  # app.run
  # ```
  class App
    alias Size = {Int32, Int32}
    alias StartHook = Proc(Api, NativeWindow, Nil)

    # registers one handler on the `Api`
    private alias Route = Proc(Api, Nil)

    getter info : AppInfo

    @routes = [] of Route
    @start_hooks = [] of StartHook

    # - *size*: initial size of the page
    # - *min_size*: the user can't make the window smaller
    # - *frameless*: hide the native title bar, the page draws its own
    #   (see the `win` API in `@radbas/view`)
    # - *color*: window and web view background. Keep it in sync with the page
    #   background: on a resize or maximize every web view briefly shows its
    #   last frame at the old size and fills the rest with this color. The
    #   window appears once the page has loaded (`SHOW_TIMEOUT` at the latest),
    #   the color fills it until the first frame is there.
    # - *icon*: PNG, the window icon on X11 (the exe resource, app bundle or
    #   .desktop file provide it elsewhere)
    # - *debug*: dev tools (F12, right click → Inspect) and debug logging
    # - *workers*: threads for async handlers
    # - *confirm_close*: the close button, Alt+F4, Cmd+Q and Dock "Quit" ask
    #   the page first (`onCloseRequest` in `@radbas/view`, e.g. about
    #   unsaved changes), which quits with `win.close()`; see `ClosePrompt`
    def initialize(@info : AppInfo, @page : Page, *,
                   @size : Size = {800, 600}, @min_size : Size = {640, 480},
                   @frameless : Bool = false, @color : NativeWindow::RGB = {255_u8, 255_u8, 255_u8},
                   @icon : Bytes? = nil, @debug : Bool = DEBUG, @workers : Int32 = 4,
                   @confirm_close : Bool = false)
    end

    # Registers *block* for `call(name, payload)` in the page, with the
    # payload as a *type*, parsed straight from the JSON (`T.from_json`:
    # `String`, a `JSON::Serializable` record, `JSON::Any` for any JSON,
    # `Nil` for none); a payload that doesn't fit is answered with an
    # `ApiError` before it runs. The result goes back with `to_json`. `Bytes`
    # in or out are binary: an `ArrayBuffer` / typed array from the page, an
    # `ArrayBuffer` back. A second block parameter gets the `Call`: messages
    # to the page while it runs, and whether the page aborted it.
    #
    # *mode* is where it runs, see `HandlerMode`: `:sync` (default, UI
    # thread) or `:async` (worker thread). Raise `ApiError` for expected
    # failures, its message reaches JS.
    #
    # ```
    # app.handle("greet", String) { |name| "hi #{name}" }
    # app.handle("thumbnail", Bytes, mode: :async) { |png| scale(png) }
    # app.handle("import", String, mode: :async) do |path, call|
    #   File.each_line(path).with_index { |line, i| call.emit(i) unless call.cancelled? }
    # end
    # ```
    def handle(name : String, type : T.class, mode : HandlerMode = :sync, &block : T, Call -> U) : self forall T, U
      @routes << ->(api : Api) { api.handle(name, type, mode, &block) }
      self
    end

    # Runs *block* on the UI thread once the window exists, before the page
    # loads. Handlers that need the window can be registered here with
    # `Api#handle`.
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
    #
    # Call it on the main thread (not from a fiber in another execution
    # context): the window lives there, see `RadbasView.ui_thread`.
    def run : Nil
      unless Thread.current.same?(RadbasView.ui_thread)
        raise "#{self.class}#run must be called on the main thread"
      end
      log_file = AppLog.setup(state_dir, @debug)
      Log.info { "#{@info.name} #{@info.version} starting" }

      begin
        open_window(Time.instant)
        Log.info { "quit" }
      rescue ex
        fail(ex, log_file)
      end
    end

    # Logs and the window placement, see `AppDirs.state`.
    def state_dir : Path
      AppDirs.state(@info.id)
    end

    # *started*: when `run` was called, for the startup times in the debug log
    private def open_window(started : Time::Instant) : Nil
      NativeWindow.app_id = @info.id
      event_loop = EventLoop.start
      NativeWindow.install_menu(@info.name)
      view = nil
      api = nil
      begin
        view = WebView.new(@info.name, @debug, state_dir)
        Log.debug { "web view created after #{elapsed_ms(started)} ms" }
        view.on_closed = -> { event_loop.terminate }
        window = configure(view)
        api = Api.new(view, @workers)
        quit = quitter(view, window, api)
        view.on_crash = ->(detail : String) { crashed(detail, quit) }

        view.on_close_request = if @confirm_close
                                  prompt = ClosePrompt.new(view, api, quit)
                                  -> { prompt.request }
                                else
                                  quit
                                end
        event_loop.on_quit_request = -> { view.request_close }
        register_builtins(api, window, quit)
        @routes.each(&.call(api))
        @start_hooks.each(&.call(api, window))

        load_page(view, started)
        event_loop.run
      ensure
        api.try &.close
        view.try &.close
        event_loop.destroy
      end
    end

    # Everything up to `show` configures the hidden window, so its first
    # frame is already right.
    private def configure(view : WebView) : NativeWindow
      view.min_size = @min_size
      view.size = @size
      view.disable_zoom
      window = NativeWindow.new(view)
      window.background = @color
      # after `size=`: Windows and macOS shrink the hidden window by the title bar, so the page keeps its size
      window.frameless! if @frameless
      @icon.try { |icon| window.icon = icon }
      window.restore_placement(placement_file)
      window
    end

    private def placement_file : Path
      state_dir / "window"
    end

    # The one way to quit, for the close button, Alt+F4, Cmd+Q, `win.close()`
    # and a crash alike: the placement has to be saved while the window still
    # exists.
    private def quitter(view : WebView, window : NativeWindow, api : Api) : Proc(Nil)
      -> do
        unless view.closed?
          window.save_placement(placement_file)
          api.close
          view.close
        end
      end
    end

    # see `WebView#on_crash`
    private def crashed(detail : String, quit : Proc(Nil)) : Nil
      Log.fatal { "the page stopped: #{detail}, quitting" }
      NativeWindow.alert("#{@info.name} stopped", "The page stopped unexpectedly (#{detail}), the app will close.\n\n" \
                                                  "Log: #{state_dir / "app.log"}")
      quit.call
    end

    # sync: they run on the UI thread, required for anything touching the window
    private def register_builtins(api : Api, window : NativeWindow, quit : Proc(Nil)) : Nil
      WindowHandler.new(window, quit).register(api)
      ShellHandler.new(window).register(api)
      LogHandler.new.register(api)
      DialogHandler.new(window).register(api)
    end

    private def load_page(view : WebView, started : Time::Instant) : Nil
      # `__debug` lets the page keep its dev tools shortcuts, `__radbasView`
      # lets `@radbas/view` warn about a version mismatch
      view.add_init_script("window.__debug = #{@debug}; window.__radbasView = #{VERSION.to_json};")
      if url = dev_url
        Log.info { "loading the page from #{url} (#{DEV_URL})" }
        view.load_url(url)
      else
        view.load(@page.files)
      end
      Log.debug { "page loading after #{elapsed_ms(started)} ms" }
      view.show_when_ready(SHOW_TIMEOUT) do |ready|
        if ready
          Log.debug { "window shown after #{elapsed_ms(started)} ms, the page has loaded" }
        else
          Log.warn { "the page hasn't loaded after #{SHOW_TIMEOUT.total_seconds} s, showing the window anyway" }
        end
      end
    end

    private def elapsed_ms(started : Time::Instant) : Int64
      (Time.instant - started).total_milliseconds.to_i64
    end

    # Debug builds load the page from `$RADBAS_VIEW_DEV_URL` if it's set,
    # e.g. the Vite dev server (`pnpm dev`): hot reload with the real
    # handlers. Release builds always show the embedded page, even with
    # `debug: true`.
    private def dev_url : String?
      ENV[DEV_URL]?.presence if DEBUG
    end

    private def fail(ex : Exception, log_file : Path?) : NoReturn
      Log.fatal(exception: ex) { "failed" } rescue nil
      message = ex.message || ex.class.name
      message += "\n\nLog: #{log_file}" if log_file
      NativeWindow.alert("#{@info.name} failed to start", message) rescue nil
      exit 1
    end
  end
end
