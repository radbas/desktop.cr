require "uri"
require "../platform/win32"
require "../platform/com"
require "../platform/webview2"
require "./win32_loader"
require "./win32_resources"
require "./win32_shared_buffers"
require "./win32_window"

module Radbas::Desktop
  # :nodoc:
  #
  # Win32 window with a WebView2 controller in its client area, created in
  # the environment all windows share (`EventLoop#environment`). Platform API
  # calls follow webview/webview's win32_edge.hh (MIT License).
  class WebView
    private POST = "(message) => window.chrome.webview.postMessage(message)"
    # The page and its files are served from here, see `load`. `.localhost`
    # names only ever mean this machine, and these requests never leave the
    # web view: `respond` answers them.
    private ORIGIN = "https://radbas.localhost/"
    # registered by `EventLoop`
    WINDOW_CLASS = "RadbasDesktop"
    # COREWEBVIEW2_PROCESS_FAILED_KIND, for the log
    private PROCESS_KINDS = {"browser", "renderer", "unresponsive renderer", "frame renderer", "utility",
                             "sandbox helper", "GPU", "PPAPI plugin", "PPAPI broker", "unknown"}

    # HWND
    getter window : Void* = Pointer(Void).null
    # ICoreWebView2Controller*
    protected getter browser : Void* = Pointer(Void).null
    # `show` maximizes the window; `NativeWindow#placement=` sets it while
    # the window is hidden
    property? show_maximized = false

    # ICoreWebView2Environment* (`EventLoop#environment`, referenced), ICoreWebView2*
    @environment = Pointer(Void).null
    @core = Pointer(Void).null

    # The WebView2 profile (caches, localStorage) goes to *state_dir*/WebView2.
    # An *owner* window stays above this one and minimizes with it.
    def initialize(title : String, debug : Bool, state_dir : Path, owner : WebView? = nil)
      instance = Kernel32.GetModuleHandleW(nil)
      # hidden until `show`; WM_NCCREATE stores self with the window
      @window = User32.CreateWindowExW(0, WINDOW_CLASS.to_utf16, title.to_utf16, User32::WS_OVERLAPPEDWINDOW,
        User32::CW_USEDEFAULT, User32::CW_USEDEFAULT, User32::CW_USEDEFAULT, User32::CW_USEDEFAULT,
        owner.try(&.window) || Pointer(Void).null, nil, instance, self.as(Void*))
      raise Error.new("can't create the window (error #{Kernel32.GetLastError})") if @window.null?
      # keeps self alive as long as the window, its window proc gets it
      track(@window)

      begin
        create_browser(state_dir / "WebView2")
        configure(debug)
        add_init_script(WebView.bridge(POST, ORIGIN, enable_shared_buffers))
      rescue ex : Com::Error
        destroy_window
        raise Error.new(ex.message, cause: ex)
      rescue ex
        destroy_window
        raise ex
      end
    end

    # Pumps messages until the controller exists (WebView2 creates it
    # asynchronously), in the shared environment.
    private def create_browser(data_dir : Path) : Nil
      failure : String? = nil
      controller = Pointer(Void).null

      environment = EventLoop.instance.environment(data_dir)
      Com.add_ref(environment)
      @environment = environment

      on_controller = Com.callback(WebView2::IID_CONTROLLER_COMPLETED) do |code, created|
        result = code.address.to_i32!
        if result < 0 || created.null?
          failure = "can't create the WebView2 controller (0x%08X)" % result.to_u32!
        else
          Com.add_ref(created)
          controller = created
        end
        Com::S_OK
      end

      begin
        result = Com.call(Int32, environment, WebView2::ENVIRONMENT_CREATE_CONTROLLER, @window, on_controller)
        failure = "can't create the WebView2 controller (0x%08X)" % result.to_u32! if result < 0
        EventLoop.instance.pump_until { failure || !controller.null? || @closed }
      ensure
        # WebView2 holds its own reference as long as it needs it
        Com.release(on_controller)
      end
      raise Error.new("the window was closed while its web view was starting") if @closed && !failure
      failure.try { |message| raise Error.new(message) }

      @browser = controller
      core = Pointer(Void).null
      Com.check(Com.call(Int32, @browser, WebView2::CONTROLLER_GET_CORE_WEBVIEW2, pointerof(core)), "get the WebView2 core")
      @core = core
    end

    private def configure(debug : Bool) : Nil
      with_settings do |settings|
        Com.check(Com.call(Int32, settings, WebView2::SETTINGS_PUT_ARE_DEV_TOOLS_ENABLED, debug ? 1 : 0), "set up the dev tools")
        Com.check(Com.call(Int32, settings, WebView2::SETTINGS_PUT_IS_STATUS_BAR_ENABLED, 0), "hide the status bar")
      end

      add_handler(WebView2::WEBVIEW_ADD_WEB_MESSAGE_RECEIVED, WebView2::IID_WEB_MESSAGE_RECEIVED,
        "receive messages") { |args| receive_message(args) }
      add_handler(WebView2::WEBVIEW_ADD_PERMISSION_REQUESTED, WebView2::IID_PERMISSION_REQUESTED,
        "handle permissions") { |args| allow_clipboard(args) }
      add_handler(WebView2::WEBVIEW_ADD_WEB_RESOURCE_REQUESTED, WebView2::IID_WEB_RESOURCE_REQUESTED,
        "serve the page") { |args| respond(args) }
      add_handler(WebView2::WEBVIEW_ADD_PROCESS_FAILED, WebView2::IID_PROCESS_FAILED,
        "watch the web view processes") { |args| process_failed(args) }
      filter = "#{ORIGIN}*".to_utf16
      Com.check(Com.call(Int32, @core, WebView2::WEBVIEW_ADD_WEB_RESOURCE_REQUESTED_FILTER, filter.to_unsafe,
        WebView2::WEB_RESOURCE_CONTEXT_ALL), "serve the page")

      fit_browser(@window)
      Com.check(Com.call(Int32, @browser, WebView2::CONTROLLER_PUT_IS_VISIBLE, 1), "show the web view")
    end

    # WebView2 fills the area around its last frame with this while a resize
    # renders, and shows it until the page has painted (white by default).
    # The window's class brush covers what's outside the web view, see
    # `NativeWindow#background=`.
    def background=(rgb : RGB)
      return if @browser.null?
      unless controller = Com.query(@browser, WebView2::IID_CONTROLLER2)
        Log.warn { "WebView2 runtime has no ICoreWebView2Controller2, can't set the background" }
        return
      end
      r, g, b = rgb
      # COREWEBVIEW2_COLOR {A, R, G, B} as one little endian value
      argb = 0xFF_u32 | (r.to_u32 << 8) | (g.to_u32 << 16) | (b.to_u32 << 24)
      result = Com.call(Int32, controller, WebView2::CONTROLLER2_PUT_DEFAULT_BACKGROUND_COLOR, argb)
      Com.release(controller)
      Log.warn { "can't set the WebView2 background (0x%08X)" % result.to_u32! } unless result == Com::S_OK
    end

    # WebView2 zooms on Ctrl + wheel, Ctrl +/-/0 and pinch on its own, also
    # before the page's script runs
    def disable_zoom : Nil
      with_settings do |settings|
        result = Com.call(Int32, settings, WebView2::SETTINGS_PUT_IS_ZOOM_CONTROL_ENABLED, 0)
        Log.warn { "can't disable WebView2 zoom (0x%08X)" % result.to_u32! } unless result == Com::S_OK

        if settings5 = Com.query(settings, WebView2::IID_SETTINGS5)
          result = Com.call(Int32, settings5, WebView2::SETTINGS5_PUT_IS_PINCH_ZOOM_ENABLED, 0)
          Com.release(settings5)
          Log.warn { "can't disable WebView2 pinch zoom (0x%08X)" % result.to_u32! } unless result == Com::S_OK
        else
          Log.warn { "WebView2 runtime has no ICoreWebView2Settings5, can't disable pinch zoom" }
        end
      end
    end

    # yields the ICoreWebView2Settings*
    private def with_settings(& : Void* ->) : Nil
      settings = Pointer(Void).null
      Com.check(Com.call(Int32, @core, WebView2::WEBVIEW_GET_SETTINGS, pointerof(settings)), "get the WebView2 settings")
      begin
        yield settings
      ensure
        Com.release(settings)
      end
    end

    # Registers an event handler (`add_*` at *slot*), *block* gets the event
    # args. It lives as long as the web view.
    private def add_handler(slot : Int32, iid : LibCom::GUID, action : String, &block : Void* -> Nil) : Nil
      handler = Com.callback(iid) do |_sender, args|
        block.call(args)
        Com::S_OK
      end
      token = 0_i64 # EventRegistrationToken, never removed
      begin
        Com.check(Com.call(Int32, @core, slot, handler, pointerof(token)), action)
      ensure
        Com.release(handler)
      end
    end

    # what the page posted, `receive` checks where from
    private def receive_message(args : Void*) : Nil
      source = com_string(args, WebView2::MESSAGE_ARGS_GET_SOURCE) || return
      # nil if the page posted something other than a string
      message = com_string(args, WebView2::MESSAGE_ARGS_TRY_GET_WEB_MESSAGE_AS_STRING) || return
      receive(message, source) unless receive_shared(message, source)
    rescue ex
      Log.error(exception: ex) { "message handler failed" } rescue nil
    end

    # the page may read the clipboard (like webview did), WebView2 would ask the user
    private def allow_clipboard(args : Void*) : Nil
      kind = 0
      Com.call(Int32, args, WebView2::PERMISSION_ARGS_GET_PERMISSION_KIND, pointerof(kind))
      return unless kind == WebView2::PERMISSION_KIND_CLIPBOARD_READ
      Com.call(Int32, args, WebView2::PERMISSION_ARGS_PUT_STATE, WebView2::PERMISSION_STATE_ALLOW)
    end

    # A WebView2 process ended. Without the browser process the web view is
    # gone for good (third party DLLs injected into it can crash it): tell
    # the user and close like the close button does, instead of leaving an
    # empty window. A crashed page is loaded again, unless it crashed right
    # after the last reload too. The others recover by themselves.
    private def process_failed(args : Void*) : Nil
      kind = -1
      Com.call(Int32, args, WebView2::PROCESS_FAILED_ARGS_GET_KIND, pointerof(kind))
      exit_code = 0
      if args2 = Com.query(args, WebView2::IID_PROCESS_FAILED_ARGS2)
        Com.call(Int32, args2, WebView2::PROCESS_FAILED_ARGS2_GET_EXIT_CODE, pointerof(exit_code))
        Com.release(args2)
      end
      failure = "WebView2 #{PROCESS_KINDS[kind]? || kind} process failed (exit code 0x%08X)" % exit_code.to_u32!

      case kind
      when WebView2::PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED
        process_gone(false, failure)
      when WebView2::PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED
        process_gone(true, failure)
      else
        Log.warn { failure }
      end
    end

    # Runs *js* in every page at document start, before its own scripts.
    # Call before `load`.
    def add_init_script(js : String) : Nil
      done = false
      result = Com::S_OK
      handler = Com.callback(WebView2::IID_SCRIPT_ADDED) do |code, _id|
        result = code.address.to_i32!
        done = true
        Com::S_OK
      end
      source = js.to_utf16
      begin
        Com.check(Com.call(Int32, @core, WebView2::WEBVIEW_ADD_SCRIPT_ON_DOCUMENT_CREATED, source.to_unsafe, handler),
          "add an init script")
        # it's added asynchronously, and has to be there for `load`
        EventLoop.instance.pump_until { done || @closed }
      ensure
        Com.release(handler)
      end
      Com.check(result, "add an init script")
    end

    private def reload : Nil
      Com.call(Int32, @core, WebView2::WEBVIEW_RELOAD)
    end

    private def navigate(url : String) : Nil
      Com.check(Com.call(Int32, @core, WebView2::WEBVIEW_NAVIGATE, url.to_utf16.to_unsafe), "load the page")
    end

    # Runs *js* in the page, the result is ignored. UI thread only.
    def eval(js : String) : Nil
      return if !loaded? || @core.null?
      source = js.to_utf16
      result = Com.call(Int32, @core, WebView2::WEBVIEW_EXECUTE_SCRIPT, source.to_unsafe, Pointer(Void).null)
      Log.warn { "can't run a script (0x%08X)" % result.to_u32! } if result < 0
    end

    def show : Nil
      User32.ShowWindow(@window, @show_maximized ? User32::SW_MAXIMIZE : User32::SW_SHOWNORMAL)
    end

    def focus : Nil
      User32.ShowWindow(@window, User32::SW_RESTORE) if User32.IsIconic(@window) != 0
      User32.SetForegroundWindow(@window)
    end

    # WM_DESTROY calls `closed`
    private def destroy_window : Nil
      User32.DestroyWindow(@window) if User32.IsWindow(@window) != 0
    end

    # From WM_DESTROY: the window is going, the controller goes with it.
    private def release : Nil
      drop_shared_buffers
      Com.call(Int32, @browser, WebView2::CONTROLLER_CLOSE) unless @browser.null?
      {@core, @browser, @environment}.each { |object| Com.release(object) unless object.null? }
      @core = @browser = @environment = Pointer(Void).null
      # no more messages to the view (WM_NCDESTROY follows)
      User32.SetWindowLongPtrW(@window, User32::GWLP_USERDATA, 0) if User32.IsWindow(@window) != 0
    end
  end
end
