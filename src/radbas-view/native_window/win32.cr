require "./win32_lib"

module RadbasView
  class NativeWindow
    private SUBCLASS_ID = 1_u64

    # must not be a closure, it is called from C
    @@subclass_proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

    @subclassed = false
    @background_brush = Pointer(Void).null

    def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      User32.MessageBoxW(nil, message.to_utf16, title.to_utf16, User32::MB_OK | User32::MB_ICONERROR)
    end

    def background=(rgb : RGB)
      r, g, b = rgb
      # COLORREF, Windows 11 only, silently ignored on older versions
      colorref = r.to_u32 | (g.to_u32 << 8) | (b.to_u32 << 16)
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_CAPTION_COLOR, pointerof(colorref), sizeof(UInt32))
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_BORDER_COLOR, pointerof(colorref), sizeof(UInt32))

      fill_host_windows(colorref)

      # WebView2 fills the area around its last frame with this while a resize
      # renders, and shows it until the page has painted (white by default)
      return if @browser.null?
      unless controller = Com.query(@browser, WebView2::IID_CONTROLLER2)
        Log.warn { "WebView2 runtime has no ICoreWebView2Controller2, can't set the background" }
        return
      end
      # COREWEBVIEW2_COLOR {A, R, G, B} as one little endian value
      argb = 0xFF_u32 | (r.to_u32 << 8) | (g.to_u32 << 16) | (b.to_u32 << 24)
      result = Com.call(Int32, controller, WebView2::CONTROLLER2_PUT_DEFAULT_BACKGROUND_COLOR, argb)
      Com.release(controller)
      Log.warn { "can't set the WebView2 background (0x%08X)" % result } unless result == Com::S_OK
    end

    # webview's window classes have no background brush, so whatever WebView2
    # hasn't rendered yet after a resize or maximize stays black. The class
    # brush makes the default WM_ERASEBKGND fill it with the color instead,
    # right away, before WebView2's next frame.
    private def fill_host_windows(colorref : UInt32)
      brush = Gdi32.CreateSolidBrush(colorref)
      if brush.null?
        Log.warn { "can't create the window background brush" }
        return
      end

      widget = @view.native_handle(Webview::NativeHandleKind::UI_WIDGET)
      {@handle, widget}.each do |hwnd|
        User32.SetClassLongPtrW(hwnd, User32::GCLP_HBRBACKGROUND, brush.address.to_i64) unless hwnd.null?
      end

      # only now that no class uses it anymore
      Gdi32.DeleteObject(@background_brush) unless @background_brush.null?
      @background_brush = brush
    end

    def frameless!
      return if @frameless
      @frameless = true
      subclass

      # force WM_NCCALCSIZE so the caption disappears right away
      User32.SetWindowPos(
        @handle, Pointer(Void).null, 0, 0, 0, 0,
        User32::SWP_FRAMECHANGED | User32::SWP_NOMOVE | User32::SWP_NOSIZE | User32::SWP_NOZORDER
      )
    end

    def drag
      nc_button_down(User32::HTCAPTION)
    end

    def resize(edge : Edge)
      nc_button_down(
        case edge
        in .n?  then User32::HTTOP
        in .s?  then User32::HTBOTTOM
        in .e?  then User32::HTRIGHT
        in .w?  then User32::HTLEFT
        in .ne? then User32::HTTOPRIGHT
        in .nw? then User32::HTTOPLEFT
        in .se? then User32::HTBOTTOMRIGHT
        in .sw? then User32::HTBOTTOMLEFT
        end
      )
    end

    def minimize
      User32.ShowWindow(@handle, User32::SW_MINIMIZE)
    end

    def maximize
      User32.ShowWindow(@handle, User32::SW_MAXIMIZE)
    end

    def restore
      User32.ShowWindow(@handle, User32::SW_RESTORE)
    end

    def maximized? : Bool
      User32.IsZoomed(@handle) != 0
    end

    def open_url(url : String)
      result = Shell32.ShellExecuteW(@handle, "open".to_utf16, url.to_utf16, nil, nil, User32::SW_SHOWNORMAL)
      # values <= 32 are error codes
      raise "could not open '#{url}' (#{result.address})" if result.address <= 32
    end

    # from the exe resource, see src/assets/app.rc
    def icon=(png : Bytes)
    end

    # "left top right bottom maximized" of the restored window, in workspace coordinates
    def placement : String?
      wp = User32::WINDOWPLACEMENT.new
      wp.length = sizeof(User32::WINDOWPLACEMENT)
      return if User32.GetWindowPlacement(@handle, pointerof(wp)) == 0

      r = wp.normal_position
      maximized = wp.show_cmd == User32::SW_MAXIMIZE ||
                  (wp.show_cmd == User32::SW_SHOWMINIMIZED && wp.flags & User32::WPF_RESTORETOMAXIMIZED != 0)
      "#{r.left} #{r.top} #{r.right} #{r.bottom} #{maximized ? 1 : 0}"
    end

    # SetWindowPlacement moves the window back onto a monitor if it's off screen
    def placement=(value : String)
      left, top, right, bottom, maximized = value.split.map(&.to_i)
      wp = User32::WINDOWPLACEMENT.new
      wp.length = sizeof(User32::WINDOWPLACEMENT)
      wp.show_cmd = (maximized == 1 ? User32::SW_MAXIMIZE : User32::SW_SHOWNORMAL).to_u32
      wp.normal_position = User32::RECT.new(left: left, top: top, right: right, bottom: bottom)
      User32.SetWindowPlacement(@handle, pointerof(wp))
    end

    def hook_close
      subclass
    end

    def install_menu(app_name : String)
    end

    # Always installed once needed, the messages are handled per feature.
    # *self* is passed as the subclass data, it lives as long as the window.
    private def subclass
      return if @subclassed
      @subclassed = true

      proc = @@subclass_proc ||= ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64, _id : UInt64, data : UInt64) : Int64 {
        NativeWindow.subclass_proc(Pointer(Void).new(data).as(NativeWindow), hwnd, msg, w, l)
      }
      Comctl32.SetWindowSubclass(@handle, proc.pointer, SUBCLASS_ID, self.as(Void*).address)
    end

    # :nodoc:
    def close_hooked? : Bool
      !@on_close_request.nil?
    end

    # hand the current mouse press over to the window manager
    private def nc_button_down(hit : Int32)
      User32.ReleaseCapture
      User32.SendMessageW(@handle, User32::WM_NCLBUTTONDOWN, hit.to_u64, 0_i64)
    end

    # :nodoc:
    def self.subclass_proc(window : NativeWindow, hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
      case msg
      when User32::WM_CLOSE
        if window.close_hooked?
          window.close_requested
          return 0_i64
        end
      when User32::WM_NCCALCSIZE
        return nc_calc_size(hwnd, w, l) if window.frameless? && w != 0
      when User32::WM_NCHITTEST
        return nc_hit_test(hwnd, w, l) if window.frameless?
      when User32::WM_NCDESTROY
        @@subclass_proc.try { |proc| Comctl32.RemoveWindowSubclass(hwnd, proc.pointer, SUBCLASS_ID) }
      end
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    rescue
      # never let an exception unwind into Windows
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    end

    # Let Windows compute the regular frame, then give the caption area back
    # to the client. Left/right/bottom keep their (invisible) resize borders,
    # so the shadow, snap layouts and native resizing keep working.
    private def self.nc_calc_size(hwnd : Void*, w : UInt64, l : Int64) : Int64
      rect_ptr = Pointer(User32::RECT).new(l.to_u64!) # rgrc[0] is the first field
      top = rect_ptr.value.top

      result = Comctl32.DefSubclassProc(hwnd, User32::WM_NCCALCSIZE, w, l)
      return result unless result == 0

      rect = rect_ptr.value
      rect.top = top
      # a maximized window overhangs the screen by the frame size
      rect.top += frame_size(hwnd) if User32.IsZoomed(hwnd) != 0
      rect_ptr.value = rect
      0_i64
    end

    # Top resize border. Only reachable where no child window covers the
    # client area; the web view covers it, so the page should call
    # `resize:n` from a thin strip at the top.
    private def self.nc_hit_test(hwnd : Void*, w : UInt64, l : Int64) : Int64
      hit = Comctl32.DefSubclassProc(hwnd, User32::WM_NCHITTEST, w, l)
      return hit unless hit == User32::HTCLIENT && User32.IsZoomed(hwnd) == 0

      window = User32::RECT.new
      User32.GetWindowRect(hwnd, pointerof(window))
      x = (l & 0xFFFF).to_i16!.to_i32
      y = ((l >> 16) & 0xFFFF).to_i16!.to_i32
      border = frame_size(hwnd)
      return hit.to_i64 unless y < window.top + border

      if x < window.left + border
        User32::HTTOPLEFT.to_i64
      elsif x >= window.right - border
        User32::HTTOPRIGHT.to_i64
      else
        User32::HTTOP.to_i64
      end
    end

    private def self.frame_size(hwnd : Void*) : Int32
      dpi = User32.GetDpiForWindow(hwnd)
      User32.GetSystemMetricsForDpi(User32::SM_CYFRAME, dpi) +
        User32.GetSystemMetricsForDpi(User32::SM_CXPADDEDBORDER, dpi)
    end
  end
end
