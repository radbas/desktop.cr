require "./com"

module Radbas::Desktop
  # :nodoc:
  #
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
    WEBVIEW_GET_SOURCE                        =  4 # (LPWSTR*)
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
    RESOURCE_ARGS_GET_DEFERRAL = 6 # (ICoreWebView2Deferral**)
    # ICoreWebView2WebResourceRequest
    REQUEST_GET_URI     = 3 # (LPWSTR*)
    REQUEST_GET_METHOD  = 5 # (LPWSTR*)
    REQUEST_GET_CONTENT = 7 # (IStream**), null without a body
    REQUEST_GET_HEADERS = 9 # (ICoreWebView2HttpRequestHeaders**)
    # ICoreWebView2HttpRequestHeaders
    HEADERS_GET_HEADER = 3 # (LPCWSTR name, LPWSTR* value)
    # ICoreWebView2Deferral
    DEFERRAL_COMPLETE = 3
    # ISequentialStream (IStream's base)
    STREAM_READ = 3 # (void*, ULONG, ULONG* read), S_FALSE at the end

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

    # ICoreWebView2Environment12, extends ICoreWebView2Environment11 (slots 3-23)
    IID_ENVIRONMENT12 = Com.guid("F503DB9B-739F-48DD-B151-FDFCF253F54E")
    # CreateSharedBuffer(UINT64 size, ICoreWebView2SharedBuffer**)
    ENVIRONMENT12_CREATE_SHARED_BUFFER = 24
    # ICoreWebView2_17, extends ICoreWebView2_16 (slots 3-115)
    IID_WEBVIEW17 = Com.guid("702E75D4-FD44-434D-9D70-1A68A6B1192A")
    # PostSharedBufferToScript(buffer*, COREWEBVIEW2_SHARED_BUFFER_ACCESS, LPCWSTR additionalDataAsJson)
    WEBVIEW17_POST_SHARED_BUFFER_TO_SCRIPT = 116
    # ICoreWebView2SharedBuffer
    SHARED_BUFFER_GET_BUFFER = 4 # (BYTE**)
    SHARED_BUFFER_CLOSE      = 7
    # COREWEBVIEW2_SHARED_BUFFER_ACCESS: the page may write to it. Writing to
    # a read only one crashes the renderer, so the page always gets this.
    SHARED_BUFFER_ACCESS_READ_WRITE = 1
  end
end
