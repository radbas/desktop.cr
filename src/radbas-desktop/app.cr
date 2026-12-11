require "json"
require "log"
require "uri"
require "./app/app_dirs"
require "./app/app_info"
require "./app/app_log"
require "./app/close_prompt"
require "./app/page"
require "./app/plugin"
require "./app/window"
require "./bridge/api"
require "./bridge/api_error"
require "./event_loop"
require "./event_loop/ui_thread"
require "./native_window"
require "./web_view"
require "./app/handler/*"

module Radbas::Desktop
  # dev tools and debug logging only in non-release builds
  DEBUG = {{ !flag?(:release) }}

  # a window shows once its page has loaded, or after this if it doesn't
  # (see `WebView#show_when_ready`)
  SHOW_TIMEOUT = 3.seconds

  # environment variable with a URL to show instead of the embedded page,
  # debug builds only (see `App#run`)
  DEV_URL = "RADBAS_DESKTOP_DEV_URL"

  # The app and its windows: `run` opens the main window (`MAIN`) with the
  # page, more open with `open_window` (or `windows.open()` in the page).
  # Handlers are registered once for every window; `Call#window` is the one
  # that called. The built-in handlers (`window`, `window/*`, `app/quit`,
  # `log`) are registered; plugins (`Dialog`, `Shell`, an app's own) are
  # added with `use`.
  #
  # ```
  # app = Radbas::Desktop::App.new(Radbas::Desktop.app_info, Radbas::Desktop.embed_page)
  # app.handle("greet", String) { |name| "hi #{name}" }
  # app.run
  # ```
  class App
    alias Size = {Int32, Int32}

    # the label of the window `run` opens
    MAIN = "main"

    getter info : AppInfo

    @router = ApiRouter.new
    @workers : Api::Workers
    # the open windows by label, in the order they opened. Changed on the UI
    # thread only, under the lock: `publish` reads it from any thread.
    @windows = {} of String => Window
    @windows_lock = Mutex.new
    @event_loop : EventLoop?
    # when `run` was called: the first window's times in the debug log count from it
    @started = Time.instant
    @start_hooks = [] of Proc(Window, Nil)
    @open_hooks = [] of Proc(Window, Nil)
    @close_hooks = [] of Proc(String, Nil)
    @all_closed : Proc(Nil)?
    # `on_start` ran
    @main_opened = false
    # `quit` was called: the last window to close ends the app
    @quitting = false
    # the label of the window that was focused last
    @focused : String?
    # a crash alert is open, see `crashed`
    @alerting = false

    # The main window's options, and the defaults of `open_window`:
    #
    # - *size*: initial size of the page
    # - *min_size*: the user can't make the window smaller
    # - *frameless*: hide the native title bar, the page draws its own
    #   (see the `win` API in `@radbas/desktop`)
    # - *fixed_size*: the user can't resize or maximize the window, and it
    #   can't get smaller than *size*. Frameless, it has no native buttons
    #   on any platform (no traffic lights on macOS): a widget
    # - *on_top*: the window stays above other apps' windows (not on
    #   Wayland, which has no way to ask for it)
    # - *first_mouse*: the first click on a window that isn't focused also
    #   reaches the page, e.g. a `data-window-drag` handle drags at once.
    #   `false` for the Mac convention, where it only focuses the window
    #   (macOS only, the first click always reaches the page elsewhere)
    # - *color*: window and web view background. Keep it in sync with the page
    #   background: on a resize or maximize every web view briefly shows its
    #   last frame at the old size and fills the rest with this color. A
    #   window appears once its page has loaded (`SHOW_TIMEOUT` at the
    #   latest), the color fills it until the first frame is there.
    # - *icon*: PNG, the window icon on X11 (the exe resource, app bundle or
    #   .desktop file provide it elsewhere)
    # - *confirm_close*: closing a window (close button, Alt+F4, Cmd+W, and
    #   quitting: Cmd+Q, Dock "Quit") asks its page first (`onCloseRequest`
    #   in `@radbas/desktop`, e.g. about unsaved changes), which closes it with
    #   `win.close()`; see `ClosePrompt`
    #
    # For the app:
    #
    # - *debug*: dev tools (F12, right click → Inspect) and debug logging
    # - *workers*: threads for async handlers
    def initialize(@info : AppInfo, @page : Page, *,
                   @size : Size = {800, 600}, @min_size : Size = {640, 480},
                   @frameless : Bool = false, @fixed_size : Bool = false, @on_top : Bool = false,
                   @first_mouse : Bool = true, @color : RGB = {255_u8, 255_u8, 255_u8}, @icon : Bytes? = nil, @debug : Bool = DEBUG, workers : Int32 = 4,
                   @confirm_close : Bool = false)
      @workers = Api::Workers.new(workers)
      register_builtins
    end

    # Registers *block* for `call(name, payload)` in the page, with the
    # payload as a *type*, parsed straight from the JSON (`T.from_json`:
    # `String`, a `JSON::Serializable` record, `JSON::Any` for any JSON,
    # `Nil` for none); a payload that doesn't fit is answered with an
    # `ApiError` before it runs. The result goes back with `to_json`. `Bytes`
    # in or out are binary: an `ArrayBuffer` / typed array from the page, an
    # `ArrayBuffer` back. A second block parameter gets the `Call`: the window
    # that called (`Call#window`), messages to the page while it runs, and
    # whether the page aborted it. One handler serves every window.
    #
    # Each name has one handler: registering a name again, or one of the
    # built-in handlers' (see `App`), raises `ArgumentError`.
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
      @router.register(name, type, mode, &block)
      self
    end

    # Adds a `Plugin`: calls its `Plugin#register`, which adds its handlers
    # with `handle`. A name it registers that has a handler already raises
    # `ArgumentError`, so a plugin can't be used twice.
    #
    # ```
    # require "radbas-desktop/plugins/dialog"
    # app.use(Radbas::Desktop::Dialog::Handler.new)
    # ```
    def use(plugin : Plugin) : self
      plugin.register(self)
      self
    end

    # Runs *block* on the UI thread once the main window exists, before its
    # page loads (once, not when the main window opens again).
    #
    # `run` blocks the main thread inside C, so plain `spawn` does not run while
    # the app runs. Background work needs its own execution context:
    #
    # ```
    # app.on_start do |window|
    #   Fiber::ExecutionContext::Isolated.new("clock") do
    #     loop do
    #       sleep 1.second
    #       app.publish("time", Time.utc.to_s("%H:%M:%S")) # thread safe, to every window
    #     end
    #   end
    # end
    # ```
    def on_start(&block : Window -> Nil) : self
      @start_hooks << block
      self
    end

    # Runs *block* on the UI thread for every window that opens, the main
    # window included, before its page loads.
    def on_window_open(&block : Window -> Nil) : self
      @open_hooks << block
      self
    end

    # Runs *block* on the UI thread with the label of every window that
    # closed, however it closed.
    def on_window_close(&block : String -> Nil) : self
      @close_hooks << block
      self
    end

    # Runs *block* on the UI thread when the last window closed by itself
    # (not after `quit`), instead of quitting: the app keeps running without
    # a window, e.g. to open one later (`dispatch` + `open_window`). On macOS
    # a click on the Dock icon opens the main window again then. Call `quit`
    # to end it.
    def on_all_closed(&block : -> Nil) : self
      @all_closed = block
      self
    end

    # Opens the main window and blocks until the app quits. If startup fails,
    # the error is logged and shown in a native dialog, and the process exits
    # with 1.
    #
    # Call it on the main thread (not from a fiber in another execution
    # context): the windows live there, see `Radbas::Desktop.ui_thread`.
    def run : Nil
      unless Thread.current.same?(Radbas::Desktop.ui_thread)
        raise "#{self.class}#run must be called on the main thread"
      end
      log_file = AppLog.setup(state_dir, @debug)
      Log.info { "#{@info.name} #{@info.version} starting" }
      @started = Time.instant

      begin
        start
        Log.info { "quit" }
      rescue ex
        fail(ex, log_file)
      end
    end

    # Logs and the windows' placements, see `AppDirs.state`.
    def state_dir : Path
      AppDirs.state(@info.id)
    end

    # Opens a window with the page at *path* (`index.html` by default; with a
    # query or hash: `index.html#/settings`, or another page of a Vite
    # multi-page build: `settings.html`), or brings the open window with
    # *label* to the front and returns it. *label* names the window (letters,
    # digits, `_` and `-`, see `Window::LABEL`): its placement is saved for
    # the next time a window with that label opens. Until then it opens
    # centered on the display of its owner, or of the focused window (not on
    # Linux, where the window manager places it). The other options default
    # to those of `App.new`; *title* to the app's name. An *owner* window
    # keeps the new one above it and closes it when it closes (on macOS the
    # new one also moves with it); *on_top* keeps it above every window.
    #
    # UI thread, once the app runs: in `on_start`, a sync handler or a
    # `dispatch` block. The window appears once its page has loaded.
    def open_window(label : String, *, path : String? = nil, title : String? = nil, size : Size? = nil,
                    min_size : Size? = nil, frameless : Bool? = nil, fixed_size : Bool? = nil,
                    on_top : Bool? = nil, first_mouse : Bool? = nil, color : RGB? = nil,
                    owner : Window? = nil, confirm_close : Bool? = nil) : Window
      ui_thread!("open_window")
      event_loop = @event_loop || raise "#{self.class}#open_window needs the app to run (on_start, a handler)"
      raise ArgumentError.new("invalid window label '#{label}'") unless Window.valid_label?(label)
      if open = window(label)
        open.focus
        return open
      end
      if owner && owner.closed?
        raise ArgumentError.new("the owner window '#{owner.label}' is closed")
      end
      page = page_location(path)
      @quitting = false
      # the first window counts from `run`, the startup time; the others from here
      started = @main_opened ? Time.instant : @started

      title ||= @info.name
      near = owner || focused_window
      view = WebView.new(title, @debug, state_dir, owner.try(&.view))
      native = begin
        configure(view, label, size, min_size, color, frameless: frameless, fixed_size: fixed_size, on_top: on_top,
          first_mouse: first_mouse, near: near.try(&.native))
      rescue ex
        view.close
        raise ex
      end
      window = Window.new(label, title, view, native, @router, @workers, owner, placement_file(label))
      view.on_close_request = close_request(window, confirm_close.nil? ? @confirm_close : confirm_close)
      view.on_closed = -> { closed(window, event_loop) }
      view.on_focus = -> { focused(window) }
      view.on_crash = ->(detail : String) { crashed(window, detail) }
      @windows_lock.synchronize { @windows[label] = window }
      Log.debug { "window '#{label}' created after #{elapsed_ms(started)} ms" }

      if label == MAIN && !@main_opened
        @main_opened = true
        @start_hooks.each(&.call(window))
      end
      @open_hooks.each(&.call(window))
      load_page(window, page, started)
      publish_event("opened", window)
      window
    end

    # The open window with *label*, nil if there is none.
    def window(label : String) : Window?
      @windows_lock.synchronize { @windows[label]? }
    end

    # The open windows, in the order they opened.
    def windows : Array(Window)
      @windows_lock.synchronize { @windows.values }
    end

    # :nodoc:
    alias LiveCounts = NamedTuple(windows: Int32, views: Int32, calls: Int32, requests: Int32, stashed: Int32,
      com_callbacks: Int32)

    # :nodoc: what the open windows still hold on to, for leak checks
    # (`spec/manual/leak_smoke.cr`). UI thread (a sync handler).
    def live_counts : LiveCounts
      open = windows
      {
        windows:       open.size,
        views:         WebView.tracked,
        calls:         open.sum(&.api.pending_calls),
        requests:      open.sum(&.view.pending_requests),
        stashed:       open.sum(&.api.stashed),
        com_callbacks: {% if flag?(:windows) %} Com.live_callbacks {% else %} 0 {% end %},
      }
    end

    # The window that was focused last, nil if it's closed.
    def focused_window : Window?
      @focused.try { |label| window(label) }
    end

    # Calls `__message(topic, payload)` in every window's page (`onTopic` in
    # `@radbas/desktop`). Safe to call from any thread. `Window#publish` sends
    # to one.
    def publish(topic : String, payload) : Nil
      windows.each(&.publish(topic, payload))
    end

    # Runs *block* on the UI thread, soon, e.g. to open a window from a
    # background thread. Safe to call from any thread; does nothing before
    # `run` and after the app quit.
    def dispatch(&block : ->) : Nil
      EventLoop.instance?.try &.dispatch(&block)
    end

    # Quits the app: every window with `confirm_close` is asked to close
    # (`Window#request_close`), the others close once all of those did, and
    # the app ends once the last one closed. A page that keeps its window
    # open stops the quit, the windows that don't ask stay open too; the next
    # window to open forgets it. *force* closes them without asking. Safe to
    # call from any thread, like Cmd+Q and Dock "Quit".
    def quit(force : Bool = false) : Nil
      dispatch do
        @quitting = true
        open = windows
        asking = force ? [] of Window : open.select(&.confirms_close?)
        if open.empty?
          @event_loop.try &.terminate
        elsif asking.empty?
          open.each(&.close_now)
        else
          asking.each(&.request_close)
        end
      end
    end

    private def start : Nil
      NativeWindow.app_id = @info.id
      event_loop = @event_loop = EventLoop.start
      begin
        NativeWindow.install_menu(@info.name)
        event_loop.on_quit_request = -> { quit }
        event_loop.on_reopen = -> { open_window(MAIN) if @windows.empty?; nil }
        open_window(MAIN)
        event_loop.run
      ensure
        @quitting = true
        windows.reverse_each(&.close_now)
        event_loop.destroy
      end
    end

    # Everything up to `show` configures the hidden window, so its first
    # frame is already right.
    private def configure(view : WebView, label : String, size : Size?, min_size : Size?, color : RGB?, *,
                          frameless : Bool?, fixed_size : Bool?, on_top : Bool?, first_mouse : Bool?,
                          near : NativeWindow?) : NativeWindow
      size ||= @size
      fixed_size = @fixed_size if fixed_size.nil?
      view.size = size
      view.disable_zoom
      native = NativeWindow.new(view)
      native.background = color || @color
      # after `size=`: Windows and macOS fit the hidden window to the new frame, so the page keeps its size
      native.frameless! if frameless.nil? ? @frameless : frameless
      native.fixed_size! if fixed_size
      native.on_top! if on_top.nil? ? @on_top : on_top
      native.first_mouse = first_mouse.nil? ? @first_mouse : first_mouse
      # after the frame changed, Windows measures it here. A fixed size is
      # also the smallest: the OS can't shrink the window either, and GTK
      # sizes a window that can't be resized to this.
      view.min_size = fixed_size ? size : min_size || @min_size
      @icon.try { |icon| native.icon = icon }
      # after the frame changes, which change the window's size; a saved placement then wins
      native.center_on(near)
      # after `fixed_size!`: a fixed-size window only gets its position back
      native.restore_placement(placement_file(label))
      native
    end

    # `window` for the main window, as before there were more
    private def placement_file(label : String) : Path
      label == MAIN ? state_dir / "window" : state_dir / "window-#{label}"
    end

    # `WebView#on_close_request`: runs inside the OS's close callback
    # (`windowShouldClose:`, `delete-event`, `WM_CLOSE`), the window closes
    # once that returned
    private def close_request(window : Window, confirm : Bool) : Proc(Nil)
      return -> { window.view.dispatch { window.close_now } } unless confirm
      prompt = ClosePrompt.new(window.view, window.api, -> { window.close_now })
      window.close_prompt = prompt
      -> { prompt.request }
    end

    # `WebView#on_closed`: the window is gone, however it was closed
    private def closed(window : Window, event_loop : EventLoop) : Nil
      window.closed
      label = window.label
      @windows_lock.synchronize { @windows.delete(label) if @windows[label]?.same?(window) }
      @focused = nil if @focused == label
      Log.debug { "window '#{label}' closed" }
      @close_hooks.each do |hook|
        hook.call(label)
      rescue ex
        Log.error(exception: ex) { "on_window_close failed" }
      end
      publish_event("closed", window)
      # quitting: the windows that don't ask close after the last one that does
      if @quitting && !(rest = windows).empty? && rest.none?(&.confirms_close?)
        # each `close_now` ends in `closed` again, the last one terminates
        rest.each(&.close_now)
        return
      end
      return unless @windows.empty?

      if (all_closed = @all_closed) && !@quitting
        all_closed.call
      else
        event_loop.terminate
      end
    end

    private def focused(window : Window) : Nil
      return if @focused == window.label
      @focused = window.label
      publish_event("focused", window)
    end

    # `window/opened`, `window/closed`, `window/focused` to every page
    # (`onWindowEvent` in `@radbas/desktop`)
    private def publish_event(kind : String, window : Window) : Nil
      publish("window/#{kind}", {label: window.label})
    end

    # see `WebView#on_crash`: the window closes, the others stay
    private def crashed(window : Window, detail : String) : Nil
      Log.error { "the page in window '#{window.label}' stopped: #{detail}, closing it" }
      # one alert at a time, a browser process that's gone takes every window
      unless @alerting
        @alerting = true
        begin
          NativeWindow.alert("#{@info.name} stopped", "The page stopped unexpectedly (#{detail}), " \
                                                      "the window will close.\n\nLog: #{state_dir / "app.log"}")
        ensure
          @alerting = false
        end
      end
      window.close_now
    end

    # sync: they run on the UI thread, required for anything touching a window
    private def register_builtins : Nil
      WindowHandler.new(self).register(@router)
      LogHandler.new.register(@router)
    end

    # *page*: see `page_location`; *started*: what the debug log's time counts from
    private def load_page(window : Window, page : {String?, String}, started : Time::Instant) : Nil
      view = window.view
      # `__debug` lets the page keep its dev tools shortcuts, `__radbasDesktop`
      # lets `@radbas/desktop` warn about a version mismatch, `__radbasWindow`
      # is the window's label (`win.label`)
      view.add_init_script("window.__debug = #{@debug}; window.__radbasDesktop = #{VERSION.to_json}; " \
                           "window.__radbasWindow = #{window.label.to_json};")
      url, path = page
      if url
        Log.info { "loading the page from #{url} (#{DEV_URL})" }
        view.load_url(url)
      else
        view.load(@page.files, path)
      end
      label = window.label
      view.show_when_ready(SHOW_TIMEOUT) do |ready|
        if ready
          Log.debug { "window '#{label}' shown after #{elapsed_ms(started)} ms, the page has loaded" }
        else
          Log.warn { "the page of window '#{label}' hasn't loaded after #{SHOW_TIMEOUT.total_seconds} s, showing it anyway" }
        end
      end
    end

    # Where a window shows *path* of the page: {the URL on the dev server
    # (`DEV_URL`) or nil, the path in the embedded page}. Raises
    # `ArgumentError` for a path that isn't one of the page's.
    protected def self.page_location(path : String?, dev : String?) : {String?, String}
      if path
        uri = URI.parse(path)
        if uri.scheme || uri.host || path.starts_with?("//")
          raise ArgumentError.new("'#{path}' isn't a path of the page")
        end
      end
      embedded = path.try(&.lchop('/')).presence || WebView::INDEX
      return {nil, embedded} unless dev
      # the dev URL as it is for the start page, it may name its own
      {path ? URI.parse(dev).resolve(path).to_s : dev, embedded}
    end

    private def page_location(path : String?) : {String?, String}
      App.page_location(path, dev_url)
    end

    private def elapsed_ms(since : Time::Instant) : Int64
      (Time.instant - since).total_milliseconds.to_i64
    end

    private def ui_thread!(name : String) : Nil
      return if Thread.current.same?(Radbas::Desktop.ui_thread)
      raise "#{self.class}##{name} must be called on the UI thread (a sync handler, on_start or dispatch)"
    end

    # Debug builds load the page from `$RADBAS_DESKTOP_DEV_URL` if it's set,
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
