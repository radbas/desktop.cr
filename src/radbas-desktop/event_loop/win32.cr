require "../platform/win32"
require "../platform/com"
require "../platform/webview2"
require "../web_view/win32_loader"

module Radbas::Desktop
  # :nodoc:
  #
  # The `GetMessageW` loop, COM on the UI thread, the window classes, a
  # message-only window whose `WM_APP` runs `drain`, and the WebView2
  # environment all web views share.
  class EventLoop
    private MESSAGE_CLASS = "RadbasDesktopDispatch"
    # HRESULT_FROM_WIN32(ERROR_INVALID_STATE)
    private INVALID_STATE = 0x8007139F_u32.to_i32!

    @message_window = Pointer(Void).null
    # ICoreWebView2Environment*, see `environment`
    @environment = Pointer(Void).null

    def initialize
      result = Ole32.CoInitializeEx(nil, Ole32::COINIT_APARTMENTTHREADED)
      raise Error.new("can't initialize COM (0x%08X)" % result.to_u32!) if result < 0
      EventLoop.enable_dpi_awareness

      instance = Kernel32.GetModuleHandleW(nil)
      register_classes(instance)
      # WM_NCCREATE stores self with the window, see `message_proc`
      @message_window = User32.CreateWindowExW(0, MESSAGE_CLASS.to_utf16, nil, 0, 0, 0, 0, 0,
        User32::HWND_MESSAGE, nil, instance, self.as(Void*))
      raise Error.new("can't create the message window (error #{Kernel32.GetLastError})") if @message_window.null?
    end

    # Per monitor v2: the window gets WM_DPICHANGED and scales itself,
    # WebView2 follows on its own.
    protected def self.enable_dpi_awareness : Nil
      return unless User32.SetProcessDpiAwarenessContext(User32::DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) == 0
      error = Kernel32.GetLastError
      # already set, by a manifest or an earlier call
      Log.warn { "can't enable per monitor DPI awareness (error #{error})" } unless error == Kernel32::ERROR_ACCESS_DENIED
    end

    # The class of the web views' windows (`WebView.window_proc`) and of the
    # message-only window.
    private def register_classes(instance : Void*) : Nil
      window_proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64 {
        WebView.window_proc(hwnd, msg, w, l)
      }
      message_proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64 {
        EventLoop.message_proc(hwnd, msg, w, l)
      }

      # the icon from the exe resources (assets/app.rc), the default one without;
      # each window fills its own background, see `NativeWindow#background=`
      icon = Pointer(UInt16).new(User32::IDI_APPLICATION.to_u64)
      window_name = WebView::WINDOW_CLASS.to_utf16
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
    def self.message_proc(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
      if msg == User32::WM_APP
        EventLoop.instance?.try &.drain
        return 0_i64
      end
      User32.DefWindowProcW(hwnd, msg, w, l)
    rescue
      # never let an exception unwind into Windows
      User32.DefWindowProcW(hwnd, msg, w, l)
    end

    # The WebView2 environment every web view creates its controller in,
    # created by the first one with its profile in *data_dir*: one browser
    # process for all windows. UI thread.
    def environment(data_dir : Path) : Void*
      return @environment unless @environment.null?

      failure : String? = nil
      created = Pointer(Void).null
      on_environment = Com.callback(WebView2::IID_ENVIRONMENT_COMPLETED) do |code, environment|
        result = code.address.to_i32!
        if result < 0 || environment.null?
          failure = environment_failure(result)
        else
          Com.add_ref(environment)
          created = environment
        end
        Com::S_OK
      end
      begin
        result = WebView::Loader.create_environment(data_dir.to_s, on_environment)
        failure = environment_failure(result) if result < 0
        pump_until { failure || !created.null? }
      ensure
        # WebView2 holds its own reference as long as it needs it
        Com.release(on_environment)
      end
      failure.try { |message| raise Error.new(message) }
      @environment = created
    end

    private def environment_failure(result : Int32) : String
      message = "can't create the WebView2 environment (0x%08X)" % result.to_u32!
      return message unless result == INVALID_STATE
      "#{message}: another process uses the same user data folder with different options"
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
      # what's still queued (dispatched blocks too) runs before the message window goes
      msg = User32::MSG.new
      while User32.PeekMessageW(pointerof(msg), nil, 0, 0, User32::PM_REMOVE) != 0
        next if msg.message == User32::WM_QUIT
        dispatch_message(pointerof(msg))
      end
      @destroyed = true
      Com.release(@environment) unless @environment.null?
      @environment = Pointer(Void).null
      User32.DestroyWindow(@message_window) unless @message_window.null?
      Ole32.CoUninitialize
    end

    # Posted, so it's safe from any thread. Modal loops (dialogs, moving and
    # resizing) dispatch it too.
    private def wake : Nil
      return unless User32.PostMessageW(@message_window, User32::WM_APP, 0, 0) == 0
      Log.error { "can't wake the UI thread (error #{Kernel32.GetLastError})" } rescue nil
    end

    # Runs the message loop until the block returns true, while WebView2
    # creates something asynchronously. Runs dispatched blocks too, like a
    # dialog's loop. A WM_QUIT (the app is quitting) fails it and is posted
    # again for `run`.
    def pump_until(&) : Nil
      msg = User32::MSG.new
      until yield
        case User32.GetMessageW(pointerof(msg), nil, 0, 0)
        when 0
          User32.PostQuitMessage(msg.w_param.to_i32!)
          raise Error.new("quit while a web view was starting")
        when -1
          raise Error.new("can't read window messages (error #{Kernel32.GetLastError})")
        end
        dispatch_message(pointerof(msg))
      end
    end

    private def dispatch_message(msg : User32::MSG*) : Nil
      User32.TranslateMessage(msg)
      User32.DispatchMessageW(msg)
    end

    protected def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      User32.MessageBoxW(nil, message.to_utf16, title.to_utf16, User32::MB_OK | User32::MB_ICONERROR)
    end

    def install_menu(app_name : String) : Nil
    end
  end
end
