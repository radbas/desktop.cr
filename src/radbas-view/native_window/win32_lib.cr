module RadbasView
  @[Link("user32")]
  lib User32
    GWL_STYLE    = -16
    GWL_EXSTYLE  = -20
    GWLP_WNDPROC =  -4

    WS_POPUP      = 0x80000000_i64
    WS_CAPTION    = 0x00C00000_i64
    WS_THICKFRAME = 0x00040000_i64
    WS_BORDER     = 0x00800000_i64
    WS_DLGFRAME   = 0x00400000_i64

    WM_ACTIVATE        = 0x0006_u32
    WM_CREATE          = 0x0001_u32
    WM_NCCALCSIZE      = 0x0083_u32
    WM_NCHITTEST       = 0x0084_u32
    WM_NCACTIVATE      = 0x0086_u32
    WM_GETMINMAXINFO   = 0x0024_u32
    WM_DPICHANGED      = 0x02E0_u32
    WM_NCPAINT         = 0x0085_u32
    WM_SYSCOMMAND      = 0x0112_u32
    WM_NCLBUTTONDOWN   = 0x00A1_u32
    WM_NCLBUTTONDBLCLK = 0x00A3_u32
    SC_SIZE            = 0xF000_u32
    SC_MOVE            = 0xF010_u32

    WS_EX_DLGMODALFRAME = 0x00000001_i64

    WM_CLOSE     = 0x0010_u32
    WM_SETICON   = 0x0080_u32
    WM_NCDESTROY = 0x0082_u32

    MB_OK        = 0x0000_u32
    MB_ICONERROR = 0x0010_u32

    WPF_RESTORETOMAXIMIZED = 0x0002_u32

    ICON_SMALL = 0
    ICON_BIG   = 1

    SWP_NOSIZE       = 0x0001_u32
    SWP_NOMOVE       = 0x0002_u32
    SWP_NOZORDER     = 0x0004_u32
    SWP_FRAMECHANGED = 0x0020_u32

    HTCLIENT      =  1
    HTCAPTION     =  2
    HTLEFT        = 10
    HTRIGHT       = 11
    HTTOP         = 12
    HTTOPLEFT     = 13
    HTTOPRIGHT    = 14
    HTBOTTOM      = 15
    HTBOTTOMLEFT  = 16
    HTBOTTOMRIGHT = 17
    HTMINBUTTON   =  8
    HTMAXBUTTON   =  9
    HTCLOSE       = 20

    SW_HIDE            = 0
    SW_SHOWNORMAL      = 1
    SW_SHOWMINIMIZED   = 2
    SW_MAXIMIZE        = 3
    SW_SHOWNOACTIVATE  = 4
    SW_SHOW            = 5
    SW_MINIMIZE        = 6
    SW_SHOWMINNOACTIVE = 7
    SW_SHOWNA          = 8
    SW_RESTORE         = 9

    GCLP_HICON   = -14
    GCLP_HICONSM = -34

    LR_DEFAULTSIZE  = 0x00000040_u32
    LR_LOADFROMFILE = 0x00000010_u32

    SM_CXFRAME        = 32
    SM_CYFRAME        = 33
    SM_CXPADDEDBORDER = 92

    struct RECT
      left : Int32
      top : Int32
      right : Int32
      bottom : Int32
    end

    struct POINT
      x : Int32
      y : Int32
    end

    struct WINDOWPLACEMENT
      length : UInt32
      flags : UInt32
      show_cmd : UInt32
      min_position : POINT
      max_position : POINT
      normal_position : RECT
    end

    struct NCCALCSIZE_PARAMS
      rgrc : RECT[3]
      lppos : Void*
    end

    fun GetWindowRect(hwnd : Void*, rect : RECT*) : Int32
    fun GetWindowPlacement(hwnd : Void*, placement : WINDOWPLACEMENT*) : Int32
    fun SetWindowPlacement(hwnd : Void*, placement : WINDOWPLACEMENT*) : Int32
    fun MessageBoxW(hwnd : Void*, text : UInt16*, caption : UInt16*, type : UInt32) : Int32
    fun GetWindowLongPtrW(hwnd : Void*, index : Int32) : Int64
    fun SetWindowLongPtrW(hwnd : Void*, index : Int32, value : Int64) : Int64
    fun DefWindowProcW(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int64
    fun SetWindowPos(
      hwnd : Void*,
      insert_after : Void*,
      x : Int32,
      y : Int32,
      cx : Int32,
      cy : Int32,
      flags : UInt32,
    ) : Int32
    fun ReleaseCapture : Int32
    fun SendMessageW(
      hwnd : Void*,
      msg : UInt32,
      wParam : UInt64,
      lParam : Int64,
    ) : Int64
    fun ShowWindow(hwnd : Void*, nCmdShow : Int32) : Int32
    fun IsZoomed(hwnd : Void*) : Int32
    fun GetDpiForWindow(hwnd : Void*) : UInt32
    fun GetSystemMetricsForDpi(index : Int32, dpi : UInt32) : Int32
    fun SetClassLongPtrW(
      hwnd : Void*,
      index : Int32,
      new_long : Int64,
    ) : Int64

    fun GetClassLongPtrW(
      hwnd : Void*,
      index : Int32,
    ) : Int64

    fun CreateIconFromResourceEx(
      bits : UInt8*,
      size : UInt32,
      icon : Int32,
      version : UInt32,
      width : Int32,
      height : Int32,
      flags : UInt32,
    ) : Void*
  end

  @[Link("comctl32")]
  lib Comctl32
    fun SetWindowSubclass(
      hwnd : Void*,
      proc : Void*,
      id : UInt64,
      data : UInt64,
    ) : Int64

    fun DefSubclassProc(
      hwnd : Void*,
      msg : UInt32,
      w : UInt64,
      l : Int64,
    ) : Int64

    fun RemoveWindowSubclass(
      hwnd : Void*,
      proc : Void*,
      id : UInt64,
    ) : Int64
  end

  @[Link("shell32")]
  lib Shell32
    fun ShellExecuteW(
      hwnd : Void*,
      operation : UInt16*,
      file : UInt16*,
      parameters : UInt16*,
      directory : UInt16*,
      show_cmd : Int32,
    ) : Void*
  end

  @[Link("dwmapi")]
  lib Dwm
    DWMWA_USE_IMMERSIVE_DARK_MODE        = 20
    DWMWA_BORDER_COLOR                   = 34
    DWMWA_CAPTION_COLOR                  = 35
    DWMWA_TEXT_COLOR                     = 36
    DWMWA_VISIBLE_FRAME_BORDER_THICKNESS = 37
    DWMWA_SYSTEMBACKDROP_TYPE            = 38
    DWMWA_WINDOW_CORNER_PREFERENCE       = 33

    struct MARGINS
      cx_left_width : Int32
      cx_right_width : Int32
      cy_top_height : Int32
      cy_bottom_height : Int32
    end

    fun DwmExtendFrameIntoClientArea(hwnd : Void*, margins : MARGINS*) : Int32
    fun DwmSetWindowAttribute(
      hwnd : Void*,
      attribute : UInt32,
      value : Void*,
      size : UInt32,
    ) : Int32

    fun DwmGetWindowAttribute(
      hwnd : Void*,
      attribute : UInt32,
      value : Void*,
      size : UInt32,
    ) : Int32
  end
end
