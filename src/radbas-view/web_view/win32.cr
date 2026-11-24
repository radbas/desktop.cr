require "uri"
require "../platform/win32"
require "../platform/com"
require "../platform/webview2"
require "./win32_loader"
require "./win32_shared_buffers"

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
    private REASONS       = {200 => "OK", 404 => "Not Found", 500 => "Internal Server Error"}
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
    # ICoreWebView2Deferral* of the calls `answer` deferred, by their event
    # args (referenced until `complete`)
    @deferrals = {} of Void* => Void*
    @min_size = {0, 0}
    # window size minus client size, see `measure_frame`
    @frame_extra = {0, 0}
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

    # Per monitor v2: the window gets WM_DPICHANGED and scales itself,
    # WebView2 follows on its own.
    protected def self.enable_dpi_awareness : Nil
      return unless User32.SetProcessDpiAwarenessContext(User32::DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) == 0
      error = Kernel32.GetLastError
      # already set, by a manifest or an earlier call
      Log.warn { "can't enable per monitor DPI awareness (error #{error})" } unless error == Kernel32::ERROR_ACCESS_DENIED
    end

    protected def self.register_classes(instance : Void*) : Nil
      return if @@classes_registered
      @@classes_registered = true

      window_proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64 {
        WebView.window_proc(hwnd, msg, w, l)
      }
      message_proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64 {
        WebView.message_proc(hwnd, msg, w, l)
      }

      # the icon from the exe resources (assets/app.rc), the default one without;
      # the background brush comes from `NativeWindow#background=`
      icon = Pointer(UInt16).new(User32::IDI_APPLICATION.to_u64)
      window_name = WINDOW_CLASS.to_utf16
      window_class = User32::WNDCLASSEXW.new(
        size: sizeof(User32::WNDCLASSEXW), wnd_proc: window_proc.pointer, instance: instance,
        icon: User32.LoadImageW(instance, icon, User32::IMAGE_ICON, 0, 0, User32::LR_DEFAULTSIZE),
        icon_small: User32.LoadImageW(instance, icon, User32::IMAGE_ICON,
          User32.GetSystemMetrics(User32::SM_CXSMICON), User32.GetSystemMetrics(User32::SM_CYSMICON), 0),
        cursor: User32.LoadCursorW(nil, Pointer(UInt16).new(User32::IDC_ARROW.to_u64)),
        class_name: window_name.to_unsafe,
      )
      message_name = MESSAGE_CLASS.to_utf16
      message_class = User32::WNDCLASSEXW.new(
        size: sizeof(User32::WNDCLASSEXW), wnd_proc: message_proc.pointer, instance: instance,
        class_name: message_name.to_unsafe,
      )
      {window_class, message_class}.each do |definition|
        next unless User32.RegisterClassExW(pointerof(definition)) == 0
        raise Error.new("can't register the window class (error #{Kernel32.GetLastError})")
      end
    end

    # :nodoc:
    def self.window_proc(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
      view = from_window(hwnd, msg, l)
      view.try(&.window_message(hwnd, msg, w, l)) || User32.DefWindowProcW(hwnd, msg, w, l)
    rescue
      # never let an exception unwind into Windows
      User32.DefWindowProcW(hwnd, msg, w, l)
    end

    # :nodoc:
    def self.message_proc(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
      view = from_window(hwnd, msg, l)
      if view && msg == User32::WM_APP
        view.drain
        return 0_i64
      end
      User32.DefWindowProcW(hwnd, msg, w, l)
    rescue
      User32.DefWindowProcW(hwnd, msg, w, l)
    end

    # The view of *hwnd*: the CreateWindowExW parameter, kept with the
    # window from WM_NCCREATE on. The view outlives its windows (`destroy`).
    private def self.from_window(hwnd : Void*, msg : UInt32, l : Int64) : WebView?
      if msg == User32::WM_NCCREATE
        # CREATESTRUCTW starts with lpCreateParams
        param = Pointer(Void*).new(l.to_u64!).value
        User32.SetWindowLongPtrW(hwnd, User32::GWLP_USERDATA, param.address.to_i64!)
      end
      data = User32.GetWindowLongPtrW(hwnd, User32::GWLP_USERDATA)
      Pointer(Void).new(data.to_u64!).as(WebView) unless data == 0
    end

    # :nodoc: the top-level window's messages, nil for the default handling.
    # *hwnd* is `window`, which isn't set yet while it's being created.
    def window_message(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64?
      case msg
      when User32::WM_CLOSE
        # the default destroys the window, which ends `run`
        close_requested ? nil : 0_i64
      when User32::WM_SIZE
        resized(hwnd, w)
        nil
      when User32::WM_MOVE, User32::WM_MOVING
        # popups (select, date pickers) are positioned in screen coordinates
        Com.call(Int32, @browser, WebView2::CONTROLLER_NOTIFY_PARENT_WINDOW_POSITION_CHANGED) unless @browser.null?
        nil
      when User32::WM_ACTIVATE
        result = User32.DefWindowProcW(hwnd, msg, w, l)
        focus_page unless Win32.low_word(w) == User32::WA_INACTIVE
        result
      when User32::WM_GETMINMAXINFO
        apply_min_size(hwnd, Pointer(User32::MINMAXINFO).new(l.to_u64!))
        0_i64
      when User32::WM_DPICHANGED
        # the window's size scaled to the new DPI, where the system wants it
        rect = Pointer(User32::RECT).new(l.to_u64!).value
        User32.SetWindowPos(hwnd, nil, rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top,
          User32::SWP_NOZORDER | User32::SWP_NOACTIVATE)
        0_i64
      when User32::WM_DESTROY
        terminate
        nil
      end
    end

    # WM_SIZE, *kind* is its wParam
    private def resized(hwnd : Void*, kind : UInt64) : Nil
      measure_frame(hwnd) if kind == User32::SIZE_RESTORED
      fit_browser(hwnd) unless kind == User32::SIZE_MINIMIZE
    end

    # keyboard focus goes back into the page when the window is activated
    private def focus_page : Nil
      return if @browser.null?
      Com.call(Int32, @browser, WebView2::CONTROLLER_MOVE_FOCUS, WebView2::MOVE_FOCUS_REASON_PROGRAMMATIC)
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

    # a request to `ORIGIN`: a file is answered right away; a call is
    # deferred before `answer` hands it on, so `complete` always finds the
    # deferral, however soon the call is answered
    private def respond(args : Void*) : Nil
      request = Pointer(Void).null
      return unless Com.call(Int32, args, WebView2::RESOURCE_ARGS_GET_REQUEST, pointerof(request)) == Com::S_OK
      begin
        uri = com_string(request, WebView2::REQUEST_GET_URI)
        method = com_string(request, WebView2::REQUEST_GET_METHOD) || "GET"
        path = uri.try { |value| URI.parse(value).path } || ""
        call = WebView.ipc?(path)
        defer(args) if call
        resource = answer(path, method, args) do
          {com_string(@core, WebView2::WEBVIEW_GET_SOURCE), request_header(request, "Content-Type"), request_body(request)}
        end
      ensure
        Com.release(request)
      end
      return unless resource
      call ? complete(args, resource) : put_response(args, resource)
    end

    # keeps *args* (referenced) until `complete`
    private def defer(args : Void*) : Nil
      deferral = Pointer(Void).null
      Com.check(Com.call(Int32, args, WebView2::RESOURCE_ARGS_GET_DEFERRAL, pointerof(deferral)), "defer a call")
      Com.add_ref(args)
      @deferrals[args] = deferral
    end

    private def request_header(request : Void*, name : String) : String?
      headers = Pointer(Void).null
      return unless Com.call(Int32, request, WebView2::REQUEST_GET_HEADERS, pointerof(headers)) == Com::S_OK
      begin
        value = Pointer(UInt16).null
        result = Com.call(Int32, headers, WebView2::HEADERS_GET_HEADER, name.to_utf16.to_unsafe, pointerof(value))
        return if value.null?
        text = String.from_utf16(value)[0]
        Ole32.CoTaskMemFree(value.as(Void*))
        text if result == Com::S_OK
      ensure
        Com.release(headers)
      end
    end

    private def request_body(request : Void*) : Bytes
      stream = Pointer(Void).null
      Com.call(Int32, request, WebView2::REQUEST_GET_CONTENT, pointerof(stream))
      return Bytes.empty if stream.null?
      io = IO::Memory.new
      buffer = Bytes.new(64 * 1024)
      begin
        loop do
          count = 0_u32
          result = Com.call(Int32, stream, WebView2::STREAM_READ, buffer.to_unsafe.as(Void*), buffer.size.to_u32, pointerof(count))
          Com.check(result, "read a request body")
          break if count == 0
          io.write(buffer[0, count])
        end
      ensure
        Com.release(stream)
      end
      io.to_slice
    end

    # Answers a call `answer` or `take_call` deferred; without a *resource*
    # it only lets go of it.
    private def complete(args : Void*, resource : Resource?) : Nil
      return if complete_shared(args, resource)
      deferral = @deferrals.delete(args) || return
      begin
        put_response(args, resource) if resource
      ensure
        Com.call(Int32, deferral, WebView2::DEFERRAL_COMPLETE)
        Com.release(deferral)
        Com.release(args)
      end
    end

    private def put_response(args : Void*, resource : Resource) : Nil
      body = resource.body
      # copies the body
      stream = Shlwapi.SHCreateMemStream(body.to_unsafe, body.size.to_u32)
      raise "can't create a stream for the response" if stream.null?
      begin
        reason = (REASONS[resource.status]? || "Error").to_utf16
        # no-store: a new build must not get the old files from the cache
        fields = "Content-Type: #{resource.type}\r\nCache-Control: no-store"
        resource.headers.try &.each { |name, value| fields += "\r\n#{name}: #{value}" }
        headers = fields.to_utf16
        response = Pointer(Void).null
        Com.check(Com.call(Int32, @environment, WebView2::ENVIRONMENT_CREATE_WEB_RESOURCE_RESPONSE,
          stream, resource.status, reason.to_unsafe, headers.to_unsafe, pointerof(response)), "create a response")
        Com.call(Int32, args, WebView2::RESOURCE_ARGS_PUT_RESPONSE, response)
        Com.release(response)
      ensure
        Com.release(stream)
      end
    end

    # calls a getter `(LPWSTR*)` at *slot*, nil if it fails
    private def com_string(object : Void*, slot : Int32) : String?
      value = Pointer(UInt16).null
      result = Com.call(Int32, object, slot, pointerof(value))
      return if value.null?
      text = String.from_utf16(value)[0]
      Ole32.CoTaskMemFree(value.as(Void*))
      text if result == Com::S_OK
    end

    def min_size=(size : {Int32, Int32})
      measure_frame(@window)
      @min_size = size
    end

    # The page's size in CSS pixels (scaled to the window's DPI).
    def size=(size : {Int32, Int32})
      dpi = User32.GetDpiForWindow(@window)
      extra_width, extra_height = measure_frame(@window)
      User32.SetWindowPos(@window, nil, 0, 0, WebView.scale(size[0], dpi) + extra_width,
        WebView.scale(size[1], dpi) + extra_height, User32::SWP_NOMOVE | User32::SWP_NOZORDER | User32::SWP_NOACTIVATE)
    end

    private def apply_min_size(hwnd : Void*, info : User32::MINMAXINFO*) : Nil
      width, height = @min_size
      return if width <= 0 && height <= 0
      dpi = User32.GetDpiForWindow(hwnd)
      # not measured here: during a restore from maximized this arrives
      # while the window still has the maximized frame
      extra_width, extra_height = @frame_extra
      value = info.value
      value.min_track_size = User32::POINT.new(x: WebView.scale(width, dpi) + extra_width,
        y: WebView.scale(height, dpi) + extra_height)
      info.value = value
    end

    # Window size minus client size. Measured, so it includes what
    # `NativeWindow#frameless!` changed; minimized and maximized windows
    # don't have their normal frame, they keep the last value.
    private def measure_frame(hwnd : Void*) : {Int32, Int32}
      if User32.IsIconic(hwnd) == 0 && User32.IsZoomed(hwnd) == 0
        window = User32::RECT.new
        client = User32::RECT.new
        if User32.GetWindowRect(hwnd, pointerof(window)) != 0 && User32.GetClientRect(hwnd, pointerof(client)) != 0
          @frame_extra = {(window.right - window.left) - client.right, (window.bottom - window.top) - client.bottom}
        end
      end
      @frame_extra
    end

    protected def self.scale(value : Int32, dpi : UInt32) : Int32
      (value.to_i64 * dpi // User32::USER_DEFAULT_SCREEN_DPI).to_i32
    end

    private def fit_browser(hwnd : Void*) : Nil
      return if @browser.null?
      bounds = User32::RECT.new
      User32.GetClientRect(hwnd, pointerof(bounds))
      {% if flag?(:aarch64) %}
        # ARM64 passes a 16 byte struct by value in two registers
        words = pointerof(bounds).as(UInt64*)
        Com.call(Int32, @browser, WebView2::CONTROLLER_PUT_BOUNDS, words[0], words[1])
      {% else %}
        # x64 passes structs over 8 bytes as a pointer to a copy
        Com.call(Int32, @browser, WebView2::CONTROLLER_PUT_BOUNDS, pointerof(bounds))
      {% end %}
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
