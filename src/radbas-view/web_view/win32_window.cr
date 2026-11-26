module RadbasView
  # The Win32 windows of `WebView` (win32.cr): the top-level window, which
  # hosts the controller, and the message-only window that runs `drain`;
  # their window procs, DPI and the page's size in CSS pixels.
  class WebView
    @min_size = {0, 0}
    # window size minus client size, see `measure_frame`
    @frame_extra = {0, 0}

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
  end
end
