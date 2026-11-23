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
    WM_SIZING          = 0x0214_u32
    WM_ENTERSIZEMOVE   = 0x0231_u32
    WM_EXITSIZEMOVE    = 0x0232_u32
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

    GCLP_HICON         = -14
    GCLP_HICONSM       = -34
    GCLP_HBRBACKGROUND = -10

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

  @[Link("ole32")]
  lib Ole32
    CLSCTX_INPROC_SERVER = 1_u32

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

  lib LibCom
    struct GUID
      data1 : UInt32
      data2 : UInt16
      data3 : UInt16
      data4 : UInt8[8]
    end

    # COMDLG_FILTERSPEC
    struct FilterSpec
      name : UInt16*
      spec : UInt16*
    end
  end

  # Calls COM interface methods by their vtable slot (IUnknown takes 0-2)
  module Com
    S_OK = 0

    # `Com.call(Int32, obj, 27, arg)` casts slot 27 of *obj*'s vtable to
    # `(this, typeof(arg)...) -> R` and calls it
    def self.call(ret : R.class, obj : Void*, slot : Int32, *args : *T) : R forall R, T
      {% begin %}
        fn = Proc(Void*, {% for t in T.type_vars %} {{ t }}, {% end %} R).new(
          obj.as(Void***).value[slot], Pointer(Void).null
        )
        fn.call(obj, *args)
      {% end %}
    end

    # IUnknown::QueryInterface, nil if *obj* doesn't implement *iid*.
    # The result has to be released.
    def self.query(obj : Void*, iid : LibCom::GUID) : Void*?
      result = Pointer(Void).null
      result if call(Int32, obj, 0, pointerof(iid), pointerof(result)) == S_OK && !result.null?
    end

    # IUnknown::Release
    def self.release(obj : Void*) : Nil
      call(UInt32, obj, 2)
    end

    # FAILED(hr) raises
    def self.check(result : Int32, action : String) : Nil
      raise "can't #{action} (0x%08X)" % result.to_u32! if result < 0
    end

    # "DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7" as in the headers
    def self.guid(text : String) : LibCom::GUID
      hex = text.delete('-')
      LibCom::GUID.new(
        data1: hex[0, 8].to_u32(16), data2: hex[8, 4].to_u16(16), data3: hex[12, 4].to_u16(16),
        data4: StaticArray(UInt8, 8).new { |i| hex[16 + i * 2, 2].to_u8(16) }
      )
    end
  end

  # The parts of WebView2.h that are used
  module WebView2
    # ICoreWebView2Controller: get_CoreWebView2(ICoreWebView2**)
    CONTROLLER_GET_CORE_WEBVIEW2 = 25
    # ICoreWebView2: get_Settings(ICoreWebView2Settings**)
    WEBVIEW_GET_SETTINGS = 3
    # ICoreWebView2Settings: put_IsZoomControlEnabled(BOOL)
    SETTINGS_PUT_IS_ZOOM_CONTROL_ENABLED = 18

    # ICoreWebView2Settings5, extends ICoreWebView2Settings4 (slots 3-28)
    IID_SETTINGS5 = Com.guid("183E7052-1D03-43A0-AB99-98E043B66B39")
    # put_IsPinchZoomEnabled(BOOL)
    SETTINGS5_PUT_IS_PINCH_ZOOM_ENABLED = 30

    # ICoreWebView2Controller2, extends ICoreWebView2Controller (slots 3-25)
    IID_CONTROLLER2 = LibCom::GUID.new(
      data1: 0xc979903e_u32, data2: 0xd4ca_u16, data3: 0x4228_u16,
      data4: StaticArray[0x92_u8, 0xeb_u8, 0x47_u8, 0xee_u8, 0x3f_u8, 0xa9_u8, 0x6e_u8, 0xab_u8]
    )
    # put_DefaultBackgroundColor(COREWEBVIEW2_COLOR)
    CONTROLLER2_PUT_DEFAULT_BACKGROUND_COLOR = 27
  end

  # The parts of ShObjIdl_core.h that are used: IFileOpenDialog / IFileSaveDialog
  module FileDialogs
    CLSID_OPEN     = Com.guid("DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7")
    CLSID_SAVE     = Com.guid("C0B4E2F3-BA21-4773-8DBA-335EC946EB8B")
    IID_OPEN       = Com.guid("D57C7288-D4AD-4768-BE02-9D969532D960")
    IID_SAVE       = Com.guid("84BCCD23-5FDE-4CDB-AEA4-AF64B83D78AB")
    IID_SHELL_ITEM = Com.guid("43826D1E-E718-42EE-BC55-A1E261C37BFE")

    # FILEOPENDIALOGOPTIONS
    FOS_OVERWRITEPROMPT  = 0x00000002_u32
    FOS_PICKFOLDERS      = 0x00000020_u32
    FOS_FORCEFILESYSTEM  = 0x00000040_u32
    FOS_ALLOWMULTISELECT = 0x00000200_u32
    FOS_PATHMUSTEXIST    = 0x00000800_u32
    FOS_FILEMUSTEXIST    = 0x00001000_u32

    SIGDN_FILESYSPATH = 0x80058000_u32

    # HRESULT_FROM_WIN32(ERROR_CANCELLED), the user closed the dialog
    CANCELLED = 0x800704C7_u32

    # IModalWindow (3) < IFileDialog (4-26) < IFileOpenDialog (27-28) / IFileSaveDialog
    SHOW                  =  3
    SET_FILE_TYPES        =  4
    SET_OPTIONS           =  9
    GET_OPTIONS           = 10
    SET_FOLDER            = 12
    SET_FILE_NAME         = 15
    SET_TITLE             = 17
    GET_RESULT            = 20
    SET_DEFAULT_EXTENSION = 22
    OPEN_GET_RESULTS      = 27

    # IShellItem
    ITEM_GET_DISPLAY_NAME = 5

    # IShellItemArray
    ARRAY_GET_COUNT   = 7
    ARRAY_GET_ITEM_AT = 8
  end
end
