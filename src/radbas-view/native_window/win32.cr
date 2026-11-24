require "../platform/win32"
require "../platform/com"
require "../platform/webview2"
require "../platform/file_dialogs"

module RadbasView
  class NativeWindow
    private SUBCLASS_ID = 1_u64

    # must not be a closure, it is called from C
    @@subclass_proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

    # see `hold_sizing_cursor`. Only one window can be in the modal move/size
    # loop at a time, so this is per class.
    @@cursor_event_proc : Proc(Void*, UInt32, Void*, Int32, Int32, UInt32, UInt32, Nil)?
    @@cursor_hook = Pointer(Void).null
    @@sizing_cursor = Pointer(Void).null

    @subclassed = false
    @background_brush = Pointer(Void).null
    # filters of the open file dialog, it may only point into them, see `with_file_dialog`
    @dialog_filters : {Array(Slice(UInt16)), Array(LibCom::FilterSpec)}?

    def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      User32.MessageBoxW(nil, message.to_utf16, title.to_utf16, User32::MB_OK | User32::MB_ICONERROR)
    end

    def background=(rgb : RGB)
      r, g, b = rgb
      # light caption text and dark system buttons on a dark color (Windows 10 2004+)
      dark = (r.to_i * 299 + g.to_i * 587 + b.to_i * 114) < 128_000 ? 1 : 0
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_USE_IMMERSIVE_DARK_MODE, pointerof(dark), sizeof(Int32))
      # COLORREF, Windows 11 only, silently ignored on older versions
      colorref = r.to_u32 | (g.to_u32 << 8) | (b.to_u32 << 16)
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_CAPTION_COLOR, pointerof(colorref), sizeof(UInt32))
      Dwm.DwmSetWindowAttribute(@handle, Dwm::DWMWA_BORDER_COLOR, pointerof(colorref), sizeof(UInt32))

      fill_window(colorref)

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
      Log.warn { "can't set the WebView2 background (0x%08X)" % result.to_u32! } unless result == Com::S_OK
    end

    # Whatever WebView2 hasn't rendered yet after a resize or maximize: the
    # class brush makes the default WM_ERASEBKGND fill it with the color right
    # away, before WebView2's next frame (black without a brush).
    private def fill_window(colorref : UInt32)
      brush = Gdi32.CreateSolidBrush(colorref)
      if brush.null?
        Log.warn { "can't create the window background brush" }
        return
      end

      # GDI handles are sign extended 32 bit values, the address can be above Int64::MAX
      User32.SetClassLongPtrW(@handle, User32::GCLP_HBRBACKGROUND, brush.address.to_i64!)

      # only now that no class uses it anymore
      Gdi32.DeleteObject(@background_brush) unless @background_brush.null?
      @background_brush = brush
    end

    def frameless!
      return if @frameless
      @frameless = true
      subclass

      before = client_size
      # force WM_NCCALCSIZE so the caption disappears right away
      User32.SetWindowPos(
        @handle, Pointer(Void).null, 0, 0, 0, 0,
        User32::SWP_FRAMECHANGED | User32::SWP_NOMOVE | User32::SWP_NOSIZE | User32::SWP_NOZORDER
      )
      return unless User32.IsWindowVisible(@handle) == 0

      # before it's shown: the caption area went to the page, shrink the window
      # by as much, so the page keeps the size `WebView#size=` gave it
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

    private def show_open_dialog(options : DialogOptions, multiple : Bool, directory : Bool) : Array(String)?
      flags = FileDialogs::FOS_FORCEFILESYSTEM | FileDialogs::FOS_PATHMUSTEXIST | FileDialogs::FOS_FILEMUSTEXIST
      flags |= FileDialogs::FOS_PICKFOLDERS if directory
      flags |= FileDialogs::FOS_ALLOWMULTISELECT if multiple

      with_file_dialog(FileDialogs::CLSID_OPEN, FileDialogs::IID_OPEN, options, flags, save: false) do |dialog|
        items = Pointer(Void).null
        Com.check(Com.call(Int32, dialog, FileDialogs::OPEN_GET_RESULTS, pointerof(items)), "read the chosen files")
        begin
          count = 0_u32
          Com.check(Com.call(Int32, items, FileDialogs::ARRAY_GET_COUNT, pointerof(count)), "read the chosen files")
          (0_u32...count).map do |i|
            item = Pointer(Void).null
            Com.check(Com.call(Int32, items, FileDialogs::ARRAY_GET_ITEM_AT, i, pointerof(item)), "read the chosen files")
            begin
              shell_item_path(item)
            ensure
              Com.release(item)
            end
          end
        ensure
          Com.release(items)
        end
      end
    end

    private def show_save_dialog(options : DialogOptions) : String?
      flags = FileDialogs::FOS_FORCEFILESYSTEM | FileDialogs::FOS_PATHMUSTEXIST | FileDialogs::FOS_OVERWRITEPROMPT

      with_file_dialog(FileDialogs::CLSID_SAVE, FileDialogs::IID_SAVE, options, flags, save: true) do |dialog|
        item = Pointer(Void).null
        Com.check(Com.call(Int32, dialog, FileDialogs::GET_RESULT, pointerof(item)), "read the chosen file")
        begin
          shell_item_path(item)
        ensure
          Com.release(item)
        end
      end
    end

    # Creates and shows the dialog (a nested message loop, owned by the window),
    # yields it if the user picked something. COM is already initialized on the
    # UI thread by `WebView`.
    private def with_file_dialog(clsid : LibCom::GUID, iid : LibCom::GUID, options : DialogOptions,
                                 flags : UInt32, save : Bool, &)
      dialog = Pointer(Void).null
      Com.check(Ole32.CoCreateInstance(pointerof(clsid), nil, Ole32::CLSCTX_INPROC_SERVER, pointerof(iid), pointerof(dialog)),
        "create the file dialog")

      begin
        current = 0_u32
        Com.call(Int32, dialog, FileDialogs::GET_OPTIONS, pointerof(current))
        Com.call(Int32, dialog, FileDialogs::SET_OPTIONS, current | flags)

        options.title.try { |title| Com.call(Int32, dialog, FileDialogs::SET_TITLE, title.to_utf16.to_unsafe) }
        directory, name = options.start
        directory.try { |dir| set_dialog_folder(dialog, dir) }
        Com.call(Int32, dialog, FileDialogs::SET_FILE_NAME, name.to_utf16.to_unsafe) if save && name

        unless options.filters.empty?
          strings = options.filters.flat_map do |filter|
            [filter.name.to_utf16, filter.extensions.join(';') { |ext| "*.#{ext}" }.to_utf16]
          end
          specs = strings.each_slice(2).map { |(label, spec)| LibCom::FilterSpec.new(name: label.to_unsafe, spec: spec.to_unsafe) }.to_a
          # kept alive until the dialog is closed
          @dialog_filters = {strings, specs}
          Com.call(Int32, dialog, FileDialogs::SET_FILE_TYPES, specs.size.to_u32, specs.to_unsafe)
          if save
            # appended when the typed name has no extension
            extension = options.filters.first.extensions.first.to_utf16
            Com.call(Int32, dialog, FileDialogs::SET_DEFAULT_EXTENSION, extension.to_unsafe)
          end
        end

        result = Com.call(Int32, dialog, FileDialogs::SHOW, @handle)
        return if result.to_u32! == FileDialogs::CANCELLED
        Com.check(result, "show the file dialog")
        yield dialog
      ensure
        @dialog_filters = nil
        Com.release(dialog)
      end
    end

    private def set_dialog_folder(dialog : Void*, path : String)
      item = Pointer(Void).null
      iid = FileDialogs::IID_SHELL_ITEM
      return unless Shell32.SHCreateItemFromParsingName(path.to_utf16, nil, pointerof(iid), pointerof(item)) == Com::S_OK
      Com.call(Int32, dialog, FileDialogs::SET_FOLDER, item)
      Com.release(item)
    end

    private def shell_item_path(item : Void*) : String
      name = Pointer(UInt16).null
      Com.check(Com.call(Int32, item, FileDialogs::ITEM_GET_DISPLAY_NAME, FileDialogs::SIGDN_FILESYSPATH, pointerof(name)),
        "read the chosen path")
      begin
        String.from_utf16(name)[0]
      ensure
        Ole32.CoTaskMemFree(name.as(Void*))
      end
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

    # SetWindowPlacement moves the window back onto a monitor if it's off screen.
    # A hidden window stays hidden, `WebView#show` maximizes it if needed.
    def placement=(value : String)
      left, top, right, bottom, maximized = value.split.map(&.to_i)
      hidden = User32.IsWindowVisible(@handle) == 0
      wp = User32::WINDOWPLACEMENT.new
      wp.length = sizeof(User32::WINDOWPLACEMENT)
      wp.show_cmd = (hidden ? User32::SW_HIDE : maximized == 1 ? User32::SW_MAXIMIZE : User32::SW_SHOWNORMAL).to_u32
      wp.normal_position = User32::RECT.new(left: left, top: top, right: right, bottom: bottom)
      User32.SetWindowPlacement(@handle, pointerof(wp))
      # Moving onto a monitor with another DPI sends WM_DPICHANGED, which
      # scales the size that was already right for that monitor. Now the window
      # is there, so the second time it stays as saved.
      User32.SetWindowPlacement(@handle, pointerof(wp))
      @view.show_maximized = maximized == 1 if hidden
    end

    def hook_close
      subclass
    end

    # WebView2 zooms on Ctrl + wheel, Ctrl +/-/0 and pinch on its own, also
    # before the page's script runs
    def disable_zoom
      @view.with_settings do |settings|
        result = Com.call(Int32, settings, WebView2::SETTINGS_PUT_IS_ZOOM_CONTROL_ENABLED, 0)
        Log.warn { "can't disable WebView2 zoom (0x%08X)" % result.to_u32! } unless result == Com::S_OK

        if settings5 = Com.query(settings, WebView2::IID_SETTINGS5)
          result = Com.call(Int32, settings5, WebView2::SETTINGS5_PUT_IS_PINCH_ZOOM_ENABLED, 0)
          Com.release(settings5)
          Log.warn { "can't disable WebView2 pinch zoom (0x%08X)" % result.to_u32! } unless result == Com::S_OK
        else
          Log.warn { "WebView2 runtime has no ICoreWebView2Settings5, can't disable pinch zoom" }
        end
      end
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
      when User32::WM_ENTERSIZEMOVE, User32::WM_SIZING, User32::WM_EXITSIZEMOVE
        size_move(msg, w)
      when User32::WM_NCDESTROY
        size_move(User32::WM_EXITSIZEMOVE, 0_u64)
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
    private def self.size_move(msg : UInt32, w : UInt64) : Nil
      case msg
      when User32::WM_ENTERSIZEMOVE
        hold_sizing_cursor
      when User32::WM_SIZING
        # the first one arrives with the first mouse move, a move loop sends none
        @@sizing_cursor = sizing_cursor(w)
        User32.SetCursor(@@sizing_cursor) unless @@sizing_cursor.null?
      else
        release_sizing_cursor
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
