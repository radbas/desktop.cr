require "./win32_lib"

class NativeWindow
  private SUBCLASS_ID = 1_u64

  # must not be a closure, it is called from C
  @@subclass_proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

  def color=(rgb : RGB)
    r, g, b = rgb
    color = r.to_u32 | (g.to_u32 << 8) | (b.to_u32 << 16)
    # Windows 11 only, silently ignored on older versions
    Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_CAPTION_COLOR, pointerof(color), sizeof(UInt32))
    Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_BORDER_COLOR, pointerof(color), sizeof(UInt32))
  end

  def frameless!
    return if @frameless
    @frameless = true

    proc = @@subclass_proc ||= ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64, _id : UInt64, _data : UInt64) : Int64 {
      NativeWindow.frameless_proc(hwnd, msg, w, l)
    }
    Comctl32.SetWindowSubclass(@handle, proc.pointer, SUBCLASS_ID, 0_u64)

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

  # hand the current mouse press over to the window manager
  private def nc_button_down(hit : Int32)
    User32.ReleaseCapture
    User32.SendMessageW(@handle, User32::WM_NCLBUTTONDOWN, hit.to_u64, 0_i64)
  end

  # :nodoc:
  def self.frameless_proc(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
    case msg
    when User32::WM_NCCALCSIZE
      return nc_calc_size(hwnd, w, l) if w != 0
    when User32::WM_NCHITTEST
      return nc_hit_test(hwnd, w, l)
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
