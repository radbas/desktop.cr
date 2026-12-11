require "../platform/win32"
require "../platform/com"

module Radbas::Desktop
  class NativeWindow
    private SUBCLASS_ID = 1_u64

    # must not be a closure, it is called from C
    @@subclass_proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

    # see `hold_sizing_cursor`. Only one window can be in the modal move/size
    # loop at a time, so this is per class.
    @@cursor_event_proc : Proc(Void*, UInt32, Void*, Int32, Int32, UInt32, UInt32, Nil)?
    @@cursor_hook = Pointer(Void).null
    @@sizing_cursor = Pointer(Void).null
    # the window in the move/size loop
    @@sizing_window = Pointer(Void).null

    @background_brush = Pointer(Void).null

    def initialize(@view : WebView)
      previous_def
      subclass
    end

    def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      User32.MessageBoxW(nil, message.to_utf16, title.to_utf16, User32::MB_OK | User32::MB_ICONERROR)
    end

    # Whether *rgb* is dark: its luma (ITU-R BT.601 weights, in thousandths)
    # is below 128 of 255.
    protected def self.dark?(rgb : RGB) : Bool
      r, g, b = rgb
      r.to_i * 299 + g.to_i * 587 + b.to_i * 114 < 128 * 1000
    end

    def background=(rgb : RGB)
      r, g, b = rgb
      # light caption text and dark system buttons on a dark color (Windows 10 2004+)
      dark = NativeWindow.dark?(rgb) ? 1 : 0
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_USE_IMMERSIVE_DARK_MODE, pointerof(dark), sizeof(Int32))
      # COLORREF, Windows 11 only, silently ignored on older versions
      colorref = r.to_u32 | (g.to_u32 << 8) | (b.to_u32 << 16)
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_CAPTION_COLOR, pointerof(colorref), sizeof(UInt32))
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_BORDER_COLOR, pointerof(colorref), sizeof(UInt32))

      fill_window(colorref)
      @view.background = rgb
    end

    # Whatever WebView2 hasn't rendered yet after a resize or maximize:
    # WM_ERASEBKGND fills it with the color right away, before WebView2's next
    # frame (black without a brush). The window's own brush, not the class's:
    # every window shares the class.
    private def fill_window(colorref : UInt32)
      brush = Gdi32.CreateSolidBrush(colorref)
      if brush.null?
        Log.warn { "can't create the window background brush" }
        return
      end
      free_brush
      @background_brush = brush
    end

    protected def free_brush : Nil
      Gdi32.DeleteObject(@background_brush) unless @background_brush.null?
      @background_brush = Pointer(Void).null
    end

    # WM_ERASEBKGND with the window's brush, nil without one (the default)
    protected def erase_background(hwnd : Void*, hdc : Void*) : Int64?
      return if @background_brush.null?
      rect = User32::RECT.new
      User32.GetClientRect(hwnd, pointerof(rect))
      User32.FillRect(hdc, pointerof(rect), @background_brush)
      1_i64
    end

    # The caption area goes to the page, see `nc_calc_size`.
    def frameless!
      return if @frameless
      @frameless = true
      frame_changed
    end

    # Without the sizing border and the maximize box: no resizing, no
    # snapping, no Win+Up. A frameless window keeps the thin fixed border, and
    # with it the shadow, see `nc_calc_size`.
    def fixed_size!
      return if @fixed_size
      @fixed_size = true
      style = User32.GetWindowLongPtrW(@handle, User32::GWL_STYLE)
      User32.SetWindowLongPtrW(@handle, User32::GWL_STYLE,
        style & ~(User32::WS_THICKFRAME | User32::WS_MAXIMIZEBOX).to_i64)
      frame_changed
    end

    # The first click in an inactive window always reaches the page here
    # (WM_MOUSEACTIVATE's default is MA_ACTIVATE).
    def first_mouse=(value : Bool)
      @first_mouse = value
    end

    # WS_EX_TOPMOST, set through the z-order
    def on_top!
      return if @on_top
      @on_top = true
      User32.SetWindowPos(
        @handle, User32::HWND_TOPMOST, 0, 0, 0, 0,
        User32::SWP_NOMOVE | User32::SWP_NOSIZE | User32::SWP_NOACTIVATE
      )
    end

    # Applies a change to the frame (`frameless!`, `fixed_size!`) right away.
    # Before the window is shown, it then grows or shrinks by what the client
    # area lost or gained, so the page keeps the size `WebView#size=` gave it.
    private def frame_changed : Nil
      before = client_size
      # force WM_NCCALCSIZE
      User32.SetWindowPos(
        @handle, Pointer(Void).null, 0, 0, 0, 0,
        User32::SWP_FRAMECHANGED | User32::SWP_NOMOVE | User32::SWP_NOSIZE | User32::SWP_NOZORDER
      )
      return unless User32.IsWindowVisible(@handle) == 0

      after = client_size
      window = User32::RECT.new
      User32.GetWindowRect(@handle, pointerof(window))
      User32.SetWindowPos(
        @handle, Pointer(Void).null, 0, 0,
        (window.right - window.left) - (after[0] - before[0]), (window.bottom - window.top) - (after[1] - before[1]),
        User32::SWP_NOMOVE | User32::SWP_NOZORDER | User32::SWP_NOACTIVATE
      )
    end

    private def client_size : {Int32, Int32}
      rect = User32::RECT.new
      User32.GetClientRect(@handle, pointerof(rect))
      {rect.right, rect.bottom}
    end

    def drag
      nc_button_down(User32::HTCAPTION)
    end

    def resize(edge : Edge)
      return if @fixed_size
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
      User32.ShowWindow(@handle, User32::SW_MAXIMIZE) unless @fixed_size
    end

    def restore
      User32.ShowWindow(@handle, User32::SW_RESTORE)
    end

    def maximized? : Bool
      User32.IsZoomed(@handle) != 0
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

    # Workspace coordinates span all monitors, so the window comes back on the
    # monitor it was saved on, and maximized there by `WebView#show`. With
    # that monitor gone, SetWindowPlacement moves it onto one that's there:
    # what `NativeWindow.restored_frame` does elsewhere. A hidden window
    # stays hidden.
    #
    # A fixed-size window keeps its size, never maximized: WM_DPICHANGED
    # scales it on a monitor with another DPI, so the page keeps its size
    # there.
    def placement=(value : String)
      left, top, right, bottom, maximized = value.split.map(&.to_i)
      if @fixed_size
        window = User32::RECT.new
        User32.GetWindowRect(@handle, pointerof(window))
        right, bottom, maximized = left + window.right - window.left, top + window.bottom - window.top, 0
      end
      hidden = User32.IsWindowVisible(@handle) == 0
      wp = User32::WINDOWPLACEMENT.new
      wp.length = sizeof(User32::WINDOWPLACEMENT)
      wp.show_cmd = (hidden ? User32::SW_HIDE : maximized == 1 ? User32::SW_MAXIMIZE : User32::SW_SHOWNORMAL).to_u32
      wp.normal_position = User32::RECT.new(left: left, top: top, right: right, bottom: bottom)
      User32.SetWindowPlacement(@handle, pointerof(wp))
      # Moving onto a monitor with another DPI sends WM_DPICHANGED, which
      # scales the size that was already right for that monitor. Now the window
      # is there, so the second time it stays as saved.
      User32.SetWindowPlacement(@handle, pointerof(wp)) unless @fixed_size
      @view.show_maximized = maximized == 1 if hidden
    end

    # Centers the hidden window on the work area of *near*'s monitor, or of
    # the monitor Windows created it on (`CW_USEDEFAULT`, the primary one).
    # Moving onto a monitor with another DPI sends WM_DPICHANGED, which
    # scales the window by its suggested rect, so the page's size is set
    # again at that monitor's DPI.
    def center_on(near : NativeWindow?)
      monitor = User32.MonitorFromWindow(near.try(&.handle) || @handle, User32::MONITOR_DEFAULTTONEAREST)
      info = User32::MONITORINFO.new
      info.size = sizeof(User32::MONITORINFO)
      return if User32.GetMonitorInfoW(monitor, pointerof(info)) == 0
      work = info.work

      if User32.MonitorFromWindow(@handle, User32::MONITOR_DEFAULTTONEAREST) != monitor
        dpi = User32.GetDpiForWindow(@handle)
        width, height = client_size
        page = {NativeWindow.unscale(width, dpi), NativeWindow.unscale(height, dpi)}
        User32.SetWindowPos(@handle, nil, work.left, work.top, 0, 0,
          User32::SWP_NOSIZE | User32::SWP_NOZORDER | User32::SWP_NOACTIVATE)
        @view.size = page unless User32.GetDpiForWindow(@handle) == dpi
      end

      window = User32::RECT.new
      User32.GetWindowRect(@handle, pointerof(window))
      width, height = window.right - window.left, window.bottom - window.top
      # larger than the work area: its top left corner stays on it, the title bar reachable
      x = work.left + Math.max((work.right - work.left - width) // 2, 0)
      y = work.top + Math.max((work.bottom - work.top - height) // 2, 0)
      User32.SetWindowPos(@handle, nil, x, y, 0, 0, User32::SWP_NOSIZE | User32::SWP_NOZORDER | User32::SWP_NOACTIVATE)
    end

    # physical pixels at *dpi* to CSS pixels, the inverse of `WebView.scale`
    protected def self.unscale(value : Int32, dpi : UInt32) : Int32
      ((value.to_i64 * User32::USER_DEFAULT_SCREEN_DPI + dpi // 2) // dpi).to_i32
    end

    def self.install_menu(app_name : String)
    end

    # Installed in `initialize`, the messages are handled per feature (the
    # sizing cursor always, the frame only when frameless). *self* is passed
    # as the subclass data, it lives as long as the window.
    private def subclass
      proc = @@subclass_proc ||= ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64, _id : UInt64, data : UInt64) : Int64 {
        NativeWindow.subclass_proc(Pointer(Void).new(data).as(NativeWindow), hwnd, msg, w, l)
      }
      Comctl32.SetWindowSubclass(@handle, proc.pointer, SUBCLASS_ID, self.as(Void*).address)
    end

    # hand the current mouse press over to the window manager
    private def nc_button_down(hit : Int32)
      User32.ReleaseCapture
      User32.SendMessageW(@handle, User32::WM_NCLBUTTONDOWN, hit.to_u64, 0_i64)
    end

    # :nodoc:
    def self.subclass_proc(window : NativeWindow, hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
      case msg
      when User32::WM_NCCALCSIZE
        return nc_calc_size(hwnd, w, l) if window.frameless? && w != 0
      when User32::WM_NCHITTEST
        return nc_hit_test(hwnd, w, l) if window.frameless? && !window.fixed_size?
      when User32::WM_ERASEBKGND
        window.erase_background(hwnd, Pointer(Void).new(w)).try { |result| return result }
      when User32::WM_ENTERSIZEMOVE, User32::WM_SIZING, User32::WM_EXITSIZEMOVE
        size_move(hwnd, msg, w)
      when User32::WM_NCDESTROY
        size_move(hwnd, User32::WM_EXITSIZEMOVE, 0_u64)
        window.free_brush
        @@subclass_proc.try { |proc| Comctl32.RemoveWindowSubclass(hwnd, proc.pointer, SUBCLASS_ID) }
      end
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    rescue
      # never let an exception unwind into Windows
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    end

    # The move/size loop sets its cursor once, when it starts. Past the min size
    # the pointer ends up over the web view, and WebView2 (another process, but
    # sharing our input queue) sets the page's cursor there, which the loop
    # never takes back. Until the loop ends, cursor changes from other
    # processes are undone.
    private def self.size_move(hwnd : Void*, msg : UInt32, w : UInt64) : Nil
      case msg
      when User32::WM_ENTERSIZEMOVE
        @@sizing_window = hwnd
        hold_sizing_cursor
      when User32::WM_SIZING
        # the first one arrives with the first mouse move, a move loop sends none
        @@sizing_cursor = sizing_cursor(w)
        User32.SetCursor(@@sizing_cursor) unless @@sizing_cursor.null?
      else
        # another window closing doesn't end this one's loop
        release_sizing_cursor if hwnd == @@sizing_window
      end
    end

    # WINEVENT_OUTOFCONTEXT runs the callback on this thread, from the loop's
    # message pump, SKIPOWNPROCESS leaves out our own `SetCursor`
    private def self.hold_sizing_cursor : Nil
      return unless @@cursor_hook.null?
      proc = @@cursor_event_proc ||= ->(_hook : Void*, _event : UInt32, _hwnd : Void*, object : Int32, _child : Int32, _thread : UInt32, _time : UInt32) : Nil {
        cursor = @@sizing_cursor
        User32.SetCursor(cursor) if object == User32::OBJID_CURSOR && !cursor.null?
        nil
      }
      @@cursor_hook = User32.SetWinEventHook(
        User32::EVENT_OBJECT_NAMECHANGE, User32::EVENT_OBJECT_NAMECHANGE, nil, proc.pointer, 0, 0,
        User32::WINEVENT_OUTOFCONTEXT | User32::WINEVENT_SKIPOWNPROCESS
      )
    end

    private def self.release_sizing_cursor : Nil
      User32.UnhookWinEvent(@@cursor_hook) unless @@cursor_hook.null?
      @@cursor_hook = Pointer(Void).null
      @@sizing_cursor = Pointer(Void).null
      @@sizing_window = Pointer(Void).null
    end

    # the cursor the move/size loop shows for a WM_SIZING edge
    private def self.sizing_cursor(edge : UInt64) : Void*
      id = case edge
           when User32::WMSZ_LEFT, User32::WMSZ_RIGHT          then User32::IDC_SIZEWE
           when User32::WMSZ_TOP, User32::WMSZ_BOTTOM          then User32::IDC_SIZENS
           when User32::WMSZ_TOPLEFT, User32::WMSZ_BOTTOMRIGHT then User32::IDC_SIZENWSE
           when User32::WMSZ_TOPRIGHT, User32::WMSZ_BOTTOMLEFT then User32::IDC_SIZENESW
           else                                                     return Pointer(Void).null
           end
      # MAKEINTRESOURCE, a shared system cursor that is never freed
      User32.LoadCursorW(nil, Pointer(UInt16).new(id.to_u64))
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
      x, y = Win32.point(l)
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
