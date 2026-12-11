module Radbas::Desktop
  @[Link("user32")]
  lib User32
    # window messages
    WM_DESTROY       = 0x0002_u32
    WM_MOVE          = 0x0003_u32
    WM_SIZE          = 0x0005_u32
    WM_ACTIVATE      = 0x0006_u32
    WM_CLOSE         = 0x0010_u32
    WM_ERASEBKGND    = 0x0014_u32
    WM_QUIT          = 0x0012_u32
    WM_GETMINMAXINFO = 0x0024_u32
    WM_NCCREATE      = 0x0081_u32
    WM_NCDESTROY     = 0x0082_u32
    WM_NCCALCSIZE    = 0x0083_u32
    WM_NCHITTEST     = 0x0084_u32
    WM_NCLBUTTONDOWN = 0x00A1_u32
    WM_SIZING        = 0x0214_u32
    WM_MOVING        = 0x0216_u32
    WM_ENTERSIZEMOVE = 0x0231_u32
    WM_EXITSIZEMOVE  = 0x0232_u32
    WM_DPICHANGED    = 0x02E0_u32
    WM_APP           = 0x8000_u32

    WS_OVERLAPPEDWINDOW = 0x00CF0000_u32
    WS_THICKFRAME       = 0x00040000_u32
    WS_MAXIMIZEBOX      = 0x00010000_u32
    CW_USEDEFAULT       = Int32::MIN
    GWL_STYLE           = -16
    GWLP_USERDATA       = -21
    # (HWND)-1, the z-order above every non-topmost window
    HWND_TOPMOST = Pointer(Void).new(-1_i64.to_u64!)
    # (HWND)-3, parent of message-only windows
    HWND_MESSAGE = Pointer(Void).new(-3_i64.to_u64!)
    # (DPI_AWARENESS_CONTEXT)-4
    DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = Pointer(Void).new(-4_i64.to_u64!)
    USER_DEFAULT_SCREEN_DPI                    = 96

    WA_INACTIVE   =      0_u64
    SIZE_RESTORED =      0_u64
    SIZE_MINIMIZE =      1_u64
    PM_REMOVE     = 0x0001_u32
    IMAGE_ICON    =      1_u32
    # IDI_APPLICATION / IDC_ARROW, as MAKEINTRESOURCE
    IDI_APPLICATION = 32512
    IDC_ARROW       = 32512

    LR_DEFAULTSIZE = 0x00000040_u32

    MB_OK        = 0x0000_u32
    MB_ICONERROR = 0x0010_u32

    WPF_RESTORETOMAXIMIZED = 0x0002_u32

    SWP_NOSIZE       = 0x0001_u32
    SWP_NOMOVE       = 0x0002_u32
    SWP_NOZORDER     = 0x0004_u32
    SWP_NOACTIVATE   = 0x0010_u32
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

    # WM_SIZING edges
    WMSZ_LEFT        = 1_u64
    WMSZ_RIGHT       = 2_u64
    WMSZ_TOP         = 3_u64
    WMSZ_TOPLEFT     = 4_u64
    WMSZ_TOPRIGHT    = 5_u64
    WMSZ_BOTTOM      = 6_u64
    WMSZ_BOTTOMLEFT  = 7_u64
    WMSZ_BOTTOMRIGHT = 8_u64

    IDC_SIZENWSE = 32642
    IDC_SIZENESW = 32643
    IDC_SIZEWE   = 32644
    IDC_SIZENS   = 32645

    EVENT_OBJECT_NAMECHANGE = 0x800C_u32
    OBJID_CURSOR            =         -9
    WINEVENT_OUTOFCONTEXT   =      0_u32
    WINEVENT_SKIPOWNPROCESS =      2_u32

    SW_HIDE          = 0
    SW_SHOWNORMAL    = 1
    SW_SHOWMINIMIZED = 2
    SW_MAXIMIZE      = 3
    SW_MINIMIZE      = 6
    SW_RESTORE       = 9

    MONITOR_DEFAULTTONEAREST = 2_u32

    SM_CYFRAME        = 33
    SM_CXPADDEDBORDER = 92
    SM_CXSMICON       = 49
    SM_CYSMICON       = 50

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

    struct MONITORINFO
      size : UInt32
      monitor : RECT
      work : RECT
      flags : UInt32
    end

    struct WINDOWPLACEMENT
      length : UInt32
      flags : UInt32
      show_cmd : UInt32
      min_position : POINT
      max_position : POINT
      normal_position : RECT
    end

    struct WNDCLASSEXW
      size : UInt32
      style : UInt32
      wnd_proc : Void*
      cls_extra : Int32
      wnd_extra : Int32
      instance : Void*
      icon : Void*
      cursor : Void*
      background : Void*
      menu_name : UInt16*
      class_name : UInt16*
      icon_small : Void*
    end

    struct MSG
      hwnd : Void*
      message : UInt32
      w_param : UInt64
      l_param : Int64
      time : UInt32
      pt : POINT
      l_private : UInt32
    end

    struct MINMAXINFO
      reserved : POINT
      max_size : POINT
      max_position : POINT
      min_track_size : POINT
      max_track_size : POINT
    end

    fun RegisterClassExW(wc : WNDCLASSEXW*) : UInt16
    fun CreateWindowExW(
      ex_style : UInt32,
      class_name : UInt16*,
      window_name : UInt16*,
      style : UInt32,
      x : Int32,
      y : Int32,
      width : Int32,
      height : Int32,
      parent : Void*,
      menu : Void*,
      instance : Void*,
      param : Void*,
    ) : Void*
    fun DestroyWindow(hwnd : Void*) : Int32
    fun IsWindow(hwnd : Void*) : Int32
    fun SetForegroundWindow(hwnd : Void*) : Int32
    fun IsWindowVisible(hwnd : Void*) : Int32
    fun IsIconic(hwnd : Void*) : Int32
    fun GetClientRect(hwnd : Void*, rect : RECT*) : Int32
    fun GetMessageW(msg : MSG*, hwnd : Void*, min : UInt32, max : UInt32) : Int32
    fun PeekMessageW(msg : MSG*, hwnd : Void*, min : UInt32, max : UInt32, remove : UInt32) : Int32
    fun TranslateMessage(msg : MSG*) : Int32
    fun DispatchMessageW(msg : MSG*) : Int64
    fun PostMessageW(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64) : Int32
    fun PostQuitMessage(code : Int32)
    fun SetProcessDpiAwarenessContext(context : Void*) : Int32
    fun GetSystemMetrics(index : Int32) : Int32
    fun LoadImageW(instance : Void*, name : UInt16*, type : UInt32, cx : Int32, cy : Int32, flags : UInt32) : Void*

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
    fun LoadCursorW(instance : Void*, name : UInt16*) : Void*
    fun SetCursor(cursor : Void*) : Void*
    fun SetWinEventHook(
      event_min : UInt32,
      event_max : UInt32,
      module : Void*,
      proc : Void*,
      process : UInt32,
      thread : UInt32,
      flags : UInt32,
    ) : Void*
    fun UnhookWinEvent(hook : Void*) : Int32
    fun ShowWindow(hwnd : Void*, nCmdShow : Int32) : Int32
    fun IsZoomed(hwnd : Void*) : Int32
    fun GetDpiForWindow(hwnd : Void*) : UInt32
    fun MonitorFromWindow(hwnd : Void*, flags : UInt32) : Void*
    fun GetMonitorInfoW(monitor : Void*, info : MONITORINFO*) : Int32
    fun GetSystemMetricsForDpi(index : Int32, dpi : UInt32) : Int32
    fun FillRect(hdc : Void*, rect : RECT*, brush : Void*) : Int32
  end

  @[Link("gdi32")]
  lib Gdi32
    fun CreateSolidBrush(color : UInt32) : Void*
    fun DeleteObject(obj : Void*) : Int32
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
    # ShellExecuteW returns at most this on failure
    SE_ERR_MAX = 32

    fun ShellExecuteW(
      hwnd : Void*,
      operation : UInt16*,
      file : UInt16*,
      parameters : UInt16*,
      directory : UInt16*,
      show_cmd : Int32,
    ) : Void*
    fun SHCreateItemFromParsingName(
      path : UInt16*,
      bind_ctx : Void*,
      riid : LibCom::GUID*,
      item : Void**,
    ) : Int32
  end

  @[Link("kernel32")]
  lib Kernel32
    LOAD_LIBRARY_SEARCH_APPLICATION_DIR = 0x00000200_u32
    ERROR_ACCESS_DENIED                 =              5

    fun GetModuleHandleW(name : UInt16*) : Void*
    fun LoadLibraryW(name : UInt16*) : Void*
    fun LoadLibraryExW(name : UInt16*, file : Void*, flags : UInt32) : Void*
    fun GetProcAddress(module : Void*, name : LibC::Char*) : Void*
    fun GetLastError : UInt32
  end

  @[Link("advapi32")]
  lib Advapi32
    # (HKEY)(ULONG_PTR)(LONG)0x8000000x, sign extended
    HKEY_CURRENT_USER  = Pointer(Void).new(0xFFFFFFFF80000001_u64)
    HKEY_LOCAL_MACHINE = Pointer(Void).new(0xFFFFFFFF80000002_u64)

    RRF_RT_REG_SZ         = 0x00000002_u32
    RRF_SUBKEY_WOW6432KEY = 0x00020000_u32

    fun RegGetValueW(
      key : Void*,
      sub_key : UInt16*,
      value : UInt16*,
      flags : UInt32,
      type : UInt32*,
      data : Void*,
      size : UInt32*,
    ) : Int32
  end

  @[Link("shlwapi")]
  lib Shlwapi
    # IStream* over a copy of *data*
    fun SHCreateMemStream(data : UInt8*, size : UInt32) : Void*
  end

  @[Link("ole32")]
  lib Ole32
    CLSCTX_INPROC_SERVER     = 1_u32
    COINIT_APARTMENTTHREADED = 2_u32

    fun CoInitializeEx(reserved : Void*, flags : UInt32) : Int32
    fun CoUninitialize

    fun CoCreateInstance(
      clsid : LibCom::GUID*,
      outer : Void*,
      context : UInt32,
      riid : LibCom::GUID*,
      object : Void**,
    ) : Int32
    fun CoTaskMemFree(pointer : Void*)
  end

  @[Link("dwmapi")]
  lib Dwm
    DWMWA_USE_IMMERSIVE_DARK_MODE = 20
    DWMWA_BORDER_COLOR            = 34
    DWMWA_CAPTION_COLOR           = 35

    fun DwmSetWindowAttribute(
      hwnd : Void*,
      attribute : UInt32,
      value : Void*,
      size : UInt32,
    ) : Int32
  end

  # :nodoc:
  #
  # The windowsx.h / minwindef.h macros for packed message parameters
  module Win32
    # LOWORD
    def self.low_word(value : Int) : UInt16
      (value & 0xFFFF).to_u16!
    end

    # GET_X_LPARAM / GET_Y_LPARAM: signed, negative on a monitor left of or
    # above the primary one
    def self.point(lparam : Int64) : {Int32, Int32}
      {(lparam & 0xFFFF).to_i16!.to_i32, ((lparam >> 16) & 0xFFFF).to_i16!.to_i32}
    end
  end
end
