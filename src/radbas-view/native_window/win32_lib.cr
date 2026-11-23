module RadbasView
  @[Link("user32")]
  lib User32
    # window messages
    WM_DESTROY       = 0x0002_u32
    WM_MOVE          = 0x0003_u32
    WM_SIZE          = 0x0005_u32
    WM_ACTIVATE      = 0x0006_u32
    WM_CLOSE         = 0x0010_u32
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
    CW_USEDEFAULT       = Int32::MIN
    GWLP_USERDATA       = -21
    GCLP_HBRBACKGROUND  = -10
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
    fun GetSystemMetricsForDpi(index : Int32, dpi : UInt32) : Int32
    fun SetClassLongPtrW(
      hwnd : Void*,
      index : Int32,
      new_long : Int64,
    ) : Int64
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

  @[Link("kernel32")]
  lib Kernel32
    LOAD_LIBRARY_SEARCH_APPLICATION_DIR = 0x00000200_u32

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

    # A COM object implemented in Crystal, see `Com.callback`
    struct Callback
      vtbl : Void**
      refs : UInt32
      iid : GUID
      # Box(Com::Invoke)
      block : Void*
    end
  end

  # Calls COM interface methods by their vtable slot (IUnknown takes 0-2)
  module Com
    S_OK          = 0
    E_NOINTERFACE = 0x80004002_u32.to_i32!
    E_POINTER     = 0x80004003_u32.to_i32!
    E_FAIL        = 0x80004005_u32.to_i32!

    alias Invoke = Proc(Void*, Void*, Int32)

    # QueryInterface, AddRef, Release, Invoke; shared by all callbacks
    @@callback_vtbl = Pointer(Void*).null
    # callbacks COM still holds; the GC only sees these references
    @@callbacks = Set(Void*).new

    # A COM object implementing *iid*: an interface with a single method after
    # IUnknown, `Invoke(a, b)` with two pointer sized arguments, which calls
    # *block* and returns its HRESULT. WebView2's completed and event handlers
    # all look like that; an HRESULT argument arrives as the low 32 bits of
    # *a* (`a.address.to_i32!`).
    #
    # Starts with one reference, owned by the caller (`release` it once
    # handed over). Freed when the last one is released. UI thread only, the
    # reference count isn't atomic. Nothing raises out of *block*, it returns
    # E_FAIL then.
    def self.callback(iid : LibCom::GUID, &block : Void*, Void* -> Int32) : Void*
      # scanned by the GC, so it keeps the boxed block alive; `@@callbacks` keeps it
      object = GC.malloc(sizeof(LibCom::Callback)).as(LibCom::Callback*)
      object.value = LibCom::Callback.new(vtbl: callback_vtbl, refs: 1, iid: iid, block: Box.box(block))
      @@callbacks << object.as(Void*)
      object.as(Void*)
    end

    private def self.callback_vtbl : Void**
      return @@callback_vtbl unless @@callback_vtbl.null?

      query = ->(this : Void*, iid : LibCom::GUID*, result : Void**) : Int32 {
        return E_POINTER if result.null?
        if Com.same_guid?(iid, IID_UNKNOWN) || Com.same_guid?(iid, this.as(LibCom::Callback*).value.iid)
          Com.count_ref(this, 1)
          result.value = this
          S_OK
        else
          result.value = Pointer(Void).null
          E_NOINTERFACE
        end
      }
      add_ref = ->(this : Void*) : UInt32 { Com.count_ref(this, 1) }
      release = ->(this : Void*) : UInt32 {
        refs = Com.count_ref(this, -1)
        @@callbacks.delete(this) if refs == 0
        refs
      }
      invoke = ->(this : Void*, a : Void*, b : Void*) : Int32 {
        begin
          Box(Invoke).unbox(this.as(LibCom::Callback*).value.block).call(a, b)
        rescue ex
          Log.for("com").error(exception: ex) { "callback failed" } rescue nil
          E_FAIL
        end
      }

      vtbl = GC.malloc_atomic(4 * sizeof(Void*)).as(Void**)
      vtbl[0] = query.pointer
      vtbl[1] = add_ref.pointer
      vtbl[2] = release.pointer
      vtbl[3] = invoke.pointer
      @@callback_vtbl = vtbl
    end

    IID_UNKNOWN = guid("00000000-0000-0000-C000-000000000046")

    # :nodoc: adds *delta* (1 or -1) to a callback's reference count, returns the new one
    def self.count_ref(this : Void*, delta : Int32) : UInt32
      object = this.as(LibCom::Callback*)
      value = object.value
      value.refs = delta > 0 ? value.refs + 1 : value.refs - 1
      object.value = value
      value.refs
    end

    # :nodoc:
    def self.same_guid?(a : LibCom::GUID*, b : LibCom::GUID) : Bool
      a.as(UInt8*).to_slice(sizeof(LibCom::GUID)) == pointerof(b).as(UInt8*).to_slice(sizeof(LibCom::GUID))
    end

    # IUnknown::AddRef
    def self.add_ref(obj : Void*) : Nil
      call(UInt32, obj, 1)
    end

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

  # The parts of WebView2.h that are used: vtable slots (IUnknown takes 0-2),
  # IIDs and enum values, from SDK 1.0.4314.35
  module WebView2
    # ICoreWebView2Environment
    ENVIRONMENT_CREATE_CONTROLLER            = 3 # (HWND, ...ControllerCompletedHandler*)
    ENVIRONMENT_CREATE_WEB_RESOURCE_RESPONSE = 4 # (IStream*, int status, LPCWSTR reason, LPCWSTR headers, response**)

    # ICoreWebView2Controller
    CONTROLLER_PUT_IS_VISIBLE                        =  4 # (BOOL)
    CONTROLLER_PUT_BOUNDS                            =  6 # (RECT)
    CONTROLLER_MOVE_FOCUS                            = 12 # (COREWEBVIEW2_MOVE_FOCUS_REASON)
    CONTROLLER_NOTIFY_PARENT_WINDOW_POSITION_CHANGED = 23
    CONTROLLER_CLOSE                                 = 24
    CONTROLLER_GET_CORE_WEBVIEW2                     = 25 # (ICoreWebView2**)

    # ICoreWebView2
    WEBVIEW_GET_SETTINGS                      =  3 # (ICoreWebView2Settings**)
    WEBVIEW_NAVIGATE                          =  5 # (LPCWSTR)
    WEBVIEW_ADD_PERMISSION_REQUESTED          = 23 # (handler*, EventRegistrationToken*)
    WEBVIEW_ADD_PROCESS_FAILED                = 25 # (handler*, EventRegistrationToken*)
    WEBVIEW_ADD_SCRIPT_ON_DOCUMENT_CREATED    = 27 # (LPCWSTR, ...CompletedHandler*)
    WEBVIEW_EXECUTE_SCRIPT                    = 29 # (LPCWSTR, ...CompletedHandler*)
    WEBVIEW_RELOAD                            = 31
    WEBVIEW_ADD_WEB_MESSAGE_RECEIVED          = 34 # (handler*, EventRegistrationToken*)
    WEBVIEW_ADD_WEB_RESOURCE_REQUESTED        = 55 # (handler*, EventRegistrationToken*)
    WEBVIEW_ADD_WEB_RESOURCE_REQUESTED_FILTER = 57 # (LPCWSTR uri, COREWEBVIEW2_WEB_RESOURCE_CONTEXT)

    # ICoreWebView2Settings (BOOL setters)
    SETTINGS_PUT_IS_STATUS_BAR_ENABLED   = 10
    SETTINGS_PUT_ARE_DEV_TOOLS_ENABLED   = 12
    SETTINGS_PUT_IS_ZOOM_CONTROL_ENABLED = 18

    # ICoreWebView2WebMessageReceivedEventArgs
    MESSAGE_ARGS_GET_SOURCE                    = 3 # (LPWSTR*)
    MESSAGE_ARGS_TRY_GET_WEB_MESSAGE_AS_STRING = 5 # (LPWSTR*)

    # ICoreWebView2PermissionRequestedEventArgs
    PERMISSION_ARGS_GET_PERMISSION_KIND = 4 # (COREWEBVIEW2_PERMISSION_KIND*)
    PERMISSION_ARGS_PUT_STATE           = 7 # (COREWEBVIEW2_PERMISSION_STATE)

    # ICoreWebView2WebResourceRequestedEventArgs
    RESOURCE_ARGS_GET_REQUEST  = 3 # (ICoreWebView2WebResourceRequest**)
    RESOURCE_ARGS_PUT_RESPONSE = 5 # (ICoreWebView2WebResourceResponse*)
    # ICoreWebView2WebResourceRequest
    REQUEST_GET_URI = 3 # (LPWSTR*)

    # ICoreWebView2ProcessFailedEventArgs
    PROCESS_FAILED_ARGS_GET_KIND = 3 # (COREWEBVIEW2_PROCESS_FAILED_KIND*)
    # ICoreWebView2ProcessFailedEventArgs2, extends ICoreWebView2ProcessFailedEventArgs
    IID_PROCESS_FAILED_ARGS2           = Com.guid("4DAB9422-46FA-4C3E-A5D2-41D2071D3680")
    PROCESS_FAILED_ARGS2_GET_EXIT_CODE = 5 # (int*)

    PERMISSION_KIND_CLIPBOARD_READ = 6
    PERMISSION_STATE_ALLOW         = 1
    WEB_RESOURCE_CONTEXT_ALL       = 0
    MOVE_FOCUS_REASON_PROGRAMMATIC = 0

    # COREWEBVIEW2_PROCESS_FAILED_KIND
    PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED = 0
    PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED  = 1

    # handlers implemented with `Com.callback`
    IID_ENVIRONMENT_COMPLETED  = Com.guid("4E8A3389-C9D8-4BD2-B6B5-124FEE6CC14D")
    IID_CONTROLLER_COMPLETED   = Com.guid("6C4819F3-C9B7-4260-8127-C9F5BDE7F68C")
    IID_SCRIPT_ADDED           = Com.guid("B99369F3-9B11-47B5-BC6F-8E7895FCEA17")
    IID_WEB_MESSAGE_RECEIVED   = Com.guid("57213F19-00E6-49FA-8E07-898EA01ECBD2")
    IID_PERMISSION_REQUESTED   = Com.guid("15E1C6A3-C72A-4DF3-91D7-D097FBEC6BFD")
    IID_WEB_RESOURCE_REQUESTED = Com.guid("AB00B74C-15F1-4646-80E8-E76341D25D71")
    IID_PROCESS_FAILED         = Com.guid("79E0AEA4-990B-42D9-AA1D-0FCC2E5BC7F1")

    # ICoreWebView2Settings5, extends ICoreWebView2Settings4 (slots 3-28)
    IID_SETTINGS5 = Com.guid("183E7052-1D03-43A0-AB99-98E043B66B39")
    # put_IsPinchZoomEnabled(BOOL)
    SETTINGS5_PUT_IS_PINCH_ZOOM_ENABLED = 30

    # ICoreWebView2Controller2, extends ICoreWebView2Controller (slots 3-25)
    IID_CONTROLLER2 = Com.guid("C979903E-D4CA-4228-92EB-47EE3FA96EAB")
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
