require "uri"
require "../platform/win32"
require "../platform/com"
require "../platform/webview2"
require "./win32_loader"
require "./win32_resources"
require "./win32_shared_buffers"
require "./win32_window"

module RadbasView
  # Win32 window with a WebView2 controller in its client area, plus a
  # message-only window that runs `drain`. Platform API calls follow
  # webview/webview's win32_edge.hh (MIT License).
  class WebView
    private POST = "(message) => window.chrome.webview.postMessage(message)"
    # The page and its files are served from here, see `load`. `.localhost`
    # names only ever mean this machine, and these requests never leave the
    # web view: `respond` answers them.
    private ORIGIN        = "https://radbas.localhost/"
    private WINDOW_CLASS  = "RadbasView"
    private MESSAGE_CLASS = "RadbasViewDispatch"
    # HRESULT_FROM_WIN32(ERROR_INVALID_STATE)
    private INVALID_STATE = 0x8007139F_u32.to_i32!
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

    @message_window = Pointer(Void).null
    # ICoreWebView2Environment*, ICoreWebView2*
    @environment = Pointer(Void).null
    @core = Pointer(Void).null
    # see `process_failed`
    @last_reload : Time::Instant? = nil

    @@classes_registered = false

    # The WebView2 profile (caches, localStorage) goes to *state_dir*/WebView2.
    def initialize(@title : String, debug : Bool, state_dir : Path)
      result = Ole32.CoInitializeEx(nil, Ole32::COINIT_APARTMENTTHREADED)
      raise Error.new("can't initialize COM (0x%08X)" % result.to_u32!) if result < 0
      WebView.enable_dpi_awareness

      instance = Kernel32.GetModuleHandleW(nil)
      WebView.register_classes(instance)
      # hidden until `show`; WM_NCCREATE stores self with the window
      @window = User32.CreateWindowExW(0, WINDOW_CLASS.to_utf16, title.to_utf16, User32::WS_OVERLAPPEDWINDOW,
        User32::CW_USEDEFAULT, User32::CW_USEDEFAULT, User32::CW_USEDEFAULT, User32::CW_USEDEFAULT,
        nil, nil, instance, self.as(Void*))
      raise Error.new("can't create the window (error #{Kernel32.GetLastError})") if @window.null?
      @message_window = User32.CreateWindowExW(0, MESSAGE_CLASS.to_utf16, nil, 0, 0, 0, 0, 0,
        User32::HWND_MESSAGE, nil, instance, self.as(Void*))
      raise Error.new("can't create the message window (error #{Kernel32.GetLastError})") if @message_window.null?

      begin
        create_browser(state_dir / "WebView2")
        configure(debug)
        add_init_script(WebView.bridge(POST, ORIGIN, enable_shared_buffers))
      rescue ex : Com::Error
        raise Error.new(ex.message, cause: ex)
      end
    end

    # Pumps messages until the environment and controller exist (WebView2
    # creates them asynchronously).
    private def create_browser(data_dir : Path) : Nil
      failure : String? = nil
      controller = Pointer(Void).null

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
      on_environment = Com.callback(WebView2::IID_ENVIRONMENT_COMPLETED) do |code, environment|
        result = code.address.to_i32!
        if result < 0 || environment.null?
          failure = environment_failure(result)
        else
          Com.add_ref(environment)
          @environment = environment
          result = Com.call(Int32, environment, WebView2::ENVIRONMENT_CREATE_CONTROLLER, @window, on_controller)
          failure = "can't create the WebView2 controller (0x%08X)" % result.to_u32! if result < 0
        end
        Com::S_OK
      end

      begin
        result = Loader.create_environment(data_dir.to_s, on_environment)
        failure = environment_failure(result) if result < 0
        pump_until { failure || !controller.null? }
      ensure
        # WebView2 holds its own references as long as it needs them
        Com.release(on_environment)
        Com.release(on_controller)
      end
      failure.try { |message| raise Error.new(message) }

      @browser = controller
      core = Pointer(Void).null
      Com.check(Com.call(Int32, @browser, WebView2::CONTROLLER_GET_CORE_WEBVIEW2, pointerof(core)), "get the WebView2 core")
      @core = core
    end

    private def environment_failure(result : Int32) : String
      message = "can't create the WebView2 environment (0x%08X)" % result.to_u32!
      return message unless result == INVALID_STATE
      "#{message}: another process uses the same user data folder with different options"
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
        Log.error { failure }
        # not from inside the WebView2 callback
        dispatch do
          message = "The web view stopped unexpectedly (exit code 0x%08X), the app will close." % exit_code.to_u32!
          User32.MessageBoxW(@window, message.to_utf16, @title.to_utf16, User32::MB_OK | User32::MB_ICONERROR)
          # through `on_close_request` if it's set, so the placement is saved
          User32.PostMessageW(@window, User32::WM_CLOSE, 0, 0)
        end
      when WebView2::PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED
        Log.error { failure }
        recent = @last_reload.try { |last| Time.instant - last < 10.seconds }
        @last_reload = Time.instant
        if recent
          Log.error { "the page crashed again, not reloading it" }
        else
          Com.call(Int32, @core, WebView2::WEBVIEW_RELOAD)
        end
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
        pump_until { done }
      ensure
        Com.release(handler)
      end
      Com.check(result, "add an init script")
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

    # Runs the event loop until `terminate`.
    def run : Nil
      msg = User32::MSG.new
      while User32.GetMessageW(pointerof(msg), nil, 0, 0) > 0
        dispatch_message(pointerof(msg))
      end
    end

    # Ends `run`, safe from any thread.
    def terminate : Nil
      dispatch { User32.PostQuitMessage(0) }
    end

    def destroy : Nil
      drop_requests
      drop_shared_buffers
      Com.call(Int32, @browser, WebView2::CONTROLLER_CLOSE) unless @browser.null?
      {@core, @browser, @environment}.each { |object| Com.release(object) unless object.null? }
      @core = @browser = @environment = Pointer(Void).null

      if User32.IsWindow(@window) != 0
        # `run` is over, WM_DESTROY needn't `terminate`
        User32.SetWindowLongPtrW(@window, User32::GWLP_USERDATA, 0)
        User32.DestroyWindow(@window)
      end
      # what's still queued (dispatched blocks too) runs before the message window goes
      msg = User32::MSG.new
      while User32.PeekMessageW(pointerof(msg), nil, 0, 0, User32::PM_REMOVE) != 0
        next if msg.message == User32::WM_QUIT
        dispatch_message(pointerof(msg))
      end
      User32.DestroyWindow(@message_window) unless @message_window.null?
      Ole32.CoUninitialize
    end

    # Posted, so it's safe from any thread. Modal loops (dialogs, moving and
    # resizing) dispatch it too.
    private def wake : Nil
      return unless User32.PostMessageW(@message_window, User32::WM_APP, 0, 0) == 0
      Log.error { "can't wake the UI thread (error #{Kernel32.GetLastError})" } rescue nil
    end

    # Runs the message loop until the block returns true. Startup only: a
    # WM_QUIT here fails it.
    private def pump_until(&) : Nil
      msg = User32::MSG.new
      until yield
        case User32.GetMessageW(pointerof(msg), nil, 0, 0)
        when  0 then raise Error.new("quit while the web view was starting")
        when -1 then raise Error.new("can't read window messages (error #{Kernel32.GetLastError})")
        end
        dispatch_message(pointerof(msg))
      end
    end

    private def dispatch_message(msg : User32::MSG*) : Nil
      User32.TranslateMessage(msg)
      User32.DispatchMessageW(msg)
    end
  end
end
