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

  struct RECT
    left : Int32
    top : Int32
    right : Int32
    bottom : Int32
  end

  struct NCCALCSIZE_PARAMS
    rgrc : RECT[3]
    lppos : Void*
  end

  fun GetWindowRect(hwnd : Void*, rect : RECT*) : Int32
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

@[Link("dwmapi")]
lib Dwm
  struct MARGINS
    cxLeftWidth : Int32
    cxRightWidth : Int32
    cyTopHeight : Int32
    cyBottomHeight : Int32
  end

  fun DwmExtendFrameIntoClientArea(hwnd : Void*, margins : MARGINS*) : Int32
end
