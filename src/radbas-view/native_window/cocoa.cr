module RadbasView
  @[Link("objc")]
  @[Link(framework: "AppKit")]
  # UTType for the dialog filters
  @[Link(framework: "UniformTypeIdentifiers")]
  lib LibObjC
    fun objc_getClass(name : LibC::Char*) : Void*
    fun sel_registerName(name : LibC::Char*) : Void*
    fun class_addMethod(cls : Void*, name : Void*, imp : Void*, types : LibC::Char*) : UInt8
    # not variadic on arm64: only call it through `ObjC.send` with the exact
    # prototype of the target method
    fun objc_msgSend : Void
  end

  module ObjC
    # `ObjC.send(Pointer(Void), obj, "setFoo:", arg)` casts objc_msgSend to
    # `(id, SEL, typeof(arg)...) -> R` and calls it
    def self.send(ret : R.class, receiver : Void*, selector : String, *args : *T) : R forall R, T
      {% begin %}
        fn = Proc(Void*, Void*, {% for t in T.type_vars %} {{ t }}, {% end %} R).new(
          (->LibObjC.objc_msgSend).pointer, Pointer(Void).null
        )
        fn.call(receiver, LibObjC.sel_registerName(selector), *args)
      {% end %}
    end

    def self.responds?(receiver : Void*, selector : String) : Bool
      send(UInt8, receiver, "respondsToSelector:", LibObjC.sel_registerName(selector)) != 0
    end

    def self.class(name : String) : Void*
      LibObjC.objc_getClass(name)
    end

    # autoreleased NSString
    def self.string(value : String) : Void*
      send(Pointer(Void), self.class("NSString"), "stringWithUTF8String:", value.to_unsafe)
    end

    def self.to_s(ns_string : Void*) : String?
      String.new(send(Pointer(UInt8), ns_string, "UTF8String")) unless ns_string.null?
    end

    def self.app : Void*
      send(Pointer(Void), self.class("NSApplication"), "sharedApplication")
    end

    # autoreleased NSMutableArray
    def self.array(items : Enumerable(Void*)) : Void*
      array = send(Pointer(Void), self.class("NSMutableArray"), "array")
      items.each { |item| send(Nil, array, "addObject:", item) unless item.null? }
      array
    end
  end

  class NativeWindow
    private NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW = 1_u64 << 15
    private NS_WINDOW_TITLE_HIDDEN                      = 1_u64

    # BOOL is `bool` on arm64 and `signed char` on x86_64, UInt8 fits both
    private YES = 1_u8
    private NO  = 0_u8

    private NS_MODAL_RESPONSE_OK = 1_i64

    private NS_ALERT_STYLE_CRITICAL                  = 2_u64
    private NS_APPLICATION_ACTIVATION_POLICY_REGULAR = 0_i64
    private NS_TERMINATE_CANCEL                      = 0_u64

    # the delegates' methods are plain C functions, they find the window here
    @@instance : NativeWindow?

    def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      app = ObjC.app
      # unbundled apps can't show windows otherwise
      ObjC.send(UInt8, app, "setActivationPolicy:", NS_APPLICATION_ACTIVATION_POLICY_REGULAR)
      ObjC.send(Nil, app, "activateIgnoringOtherApps:", YES)

      alert = ObjC.send(Pointer(Void), ObjC.class("NSAlert"), "new")
      ObjC.send(Nil, alert, "setAlertStyle:", NS_ALERT_STYLE_CRITICAL)
      ObjC.send(Nil, alert, "setMessageText:", ObjC.string(title))
      ObjC.send(Nil, alert, "setInformativeText:", ObjC.string(message))
      ObjC.send(Int64, alert, "runModal")
    end

    # WKWebView is the window's content view and paints opaque white until the
    # page has painted, and around its last frame while a resize renders.
    # Without its own background the window's shows through instead.
    def background=(rgb : RGB)
      r, g, b = rgb
      color = ObjC.send(Pointer(Void), ObjC.class("NSColor"), "colorWithSRGBRed:green:blue:alpha:",
        r / 255.0, g / 255.0, b / 255.0, 1.0)
      ObjC.send(Nil, @handle, "setBackgroundColor:", color)

      # KVC resolves the key to the private `_setDrawsBackground:`, an unknown key raises
      if ObjC.responds?(@browser, "_setDrawsBackground:")
        no = ObjC.send(Pointer(Void), ObjC.class("NSNumber"), "numberWithBool:", 0_u8)
        ObjC.send(Nil, @browser, "setValue:forKey:", no, ObjC.string("drawsBackground"))
      end

      # rubber band / overscroll area (macOS 12+)
      if ObjC.responds?(@browser, "setUnderPageBackgroundColor:")
        ObjC.send(Nil, @browser, "setUnderPageBackgroundColor:", color)
      end
    end

    # Keeps the traffic lights and native resizing, the content extends below
    # a transparent title bar. Must be called after `WebView#size=`, which
    # resets the style mask.
    def frameless!
      return if @frameless
      @frameless = true

      mask = ObjC.send(UInt64, @handle, "styleMask")
      ObjC.send(Nil, @handle, "setStyleMask:", mask | NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW)
      ObjC.send(Nil, @handle, "setTitlebarAppearsTransparent:", YES)
      ObjC.send(Nil, @handle, "setTitleVisibility:", NS_WINDOW_TITLE_HIDDEN)
    end

    def drag
      app = ObjC.send(Pointer(Void), ObjC.class("NSApplication"), "sharedApplication")
      event = ObjC.send(Pointer(Void), app, "currentEvent")
      ObjC.send(Nil, @handle, "performWindowDragWithEvent:", event) unless event.null?
    end

    def resize(edge : Edge)
      # native resize borders are kept in frameless mode
    end

    def minimize
      ObjC.send(Nil, @handle, "miniaturize:", Pointer(Void).null)
    end

    def maximize
      ObjC.send(Nil, @handle, "zoom:", Pointer(Void).null) unless maximized?
    end

    def restore
      ObjC.send(Nil, @handle, "zoom:", Pointer(Void).null) if maximized?
    end

    def maximized? : Bool
      ObjC.send(UInt8, @handle, "isZoomed") != 0
    end

    # from the app bundle, see build.sh
    def icon=(png : Bytes)
    end

    # WKWebView has no zoom shortcuts, and pinch only zooms with
    # `allowsMagnification`, which is off by default
    def disable_zoom
    end

    # NSWindow's own frame string, restored with `setFrameFromString:`
    def placement : String?
      ObjC.to_s(ObjC.send(Pointer(Void), @handle, "stringWithSavedFrame"))
    end

    def placement=(value : String)
      ObjC.send(Nil, @handle, "setFrameFromString:", ObjC.string(value))
    end

    # Adds the methods to webview's delegate classes, which have no
    # `windowShouldClose:` (close button, Cmd+W) and `applicationShouldTerminate:`
    # (Cmd+Q, Dock "Quit"). Both cancel, `close_requested` quits on its own.
    # Cancelling also cancels a logout or shutdown.
    def hook_close
      @@instance = self

      should_close = ->(_self : Void*, _cmd : Void*, _sender : Void*) : UInt8 {
        NativeWindow.instance.try &.close_requested
        0_u8
      }
      should_terminate = ->(_self : Void*, _cmd : Void*, _sender : Void*) : UInt64 {
        NativeWindow.instance.try &.close_requested
        NS_TERMINATE_CANCEL
      }
      LibObjC.class_addMethod(ObjC.class("WebviewNSWindowDelegate"), LibObjC.sel_registerName("windowShouldClose:"),
        should_close.pointer, "c@:@")
      LibObjC.class_addMethod(ObjC.class("WebviewAppDelegate"), LibObjC.sel_registerName("applicationShouldTerminate:"),
        should_terminate.pointer, "Q@:@")
    end

    # :nodoc:
    def self.instance : NativeWindow?
      @@instance
    end

    # Without a main menu Cmd+C / Cmd+V / Cmd+Q etc. do nothing: WKWebView gets
    # them through the Edit menu. Items with a nil target go to the first responder.
    def install_menu(app_name : String)
      bar = ObjC.send(Pointer(Void), ObjC.class("NSMenu"), "new")
      submenu(bar, app_name, [
        {"Hide #{app_name}", "hide:", "h"},
        nil,
        {"Quit #{app_name}", "terminate:", "q"},
      ])
      submenu(bar, "Edit", [
        {"Undo", "undo:", "z"},
        {"Redo", "redo:", "Z"},
        nil,
        {"Cut", "cut:", "x"},
        {"Copy", "copy:", "c"},
        {"Paste", "paste:", "v"},
        {"Select All", "selectAll:", "a"},
      ])
      submenu(bar, "Window", [
        {"Minimize", "performMiniaturize:", "m"},
        {"Close", "performClose:", "w"},
      ])
      ObjC.send(Nil, ObjC.app, "setMainMenu:", bar)
    end

    # nil items are separators, an uppercase key implies Shift
    private def submenu(bar : Void*, title : String, items : Array({String, String, String}?))
      menu = ObjC.send(Pointer(Void), ObjC.send(Pointer(Void), ObjC.class("NSMenu"), "alloc"), "initWithTitle:", ObjC.string(title))
      items.each do |item|
        if item
          label, action, key = item
          ObjC.send(Pointer(Void), menu, "addItemWithTitle:action:keyEquivalent:",
            ObjC.string(label), LibObjC.sel_registerName(action), ObjC.string(key))
        else
          ObjC.send(Nil, menu, "addItem:", ObjC.send(Pointer(Void), ObjC.class("NSMenuItem"), "separatorItem"))
        end
      end
      entry = ObjC.send(Pointer(Void), ObjC.class("NSMenuItem"), "new")
      ObjC.send(Nil, entry, "setSubmenu:", menu)
      ObjC.send(Nil, bar, "addItem:", entry)
    end

    private def show_open_dialog(options : DialogOptions, multiple : Bool, directory : Bool) : Array(String)?
      panel = ObjC.send(Pointer(Void), ObjC.class("NSOpenPanel"), "openPanel")
      ObjC.send(Nil, panel, "setCanChooseFiles:", directory ? NO : YES)
      ObjC.send(Nil, panel, "setCanChooseDirectories:", directory ? YES : NO)
      ObjC.send(Nil, panel, "setAllowsMultipleSelection:", multiple ? YES : NO)
      setup_panel(panel, options, save: false)
      return unless run_panel(panel)

      urls = ObjC.send(Pointer(Void), panel, "URLs")
      (0_u64...ObjC.send(UInt64, urls, "count")).compact_map do |i|
        url_path(ObjC.send(Pointer(Void), urls, "objectAtIndex:", i))
      end
    end

    # NSSavePanel asks before overwriting on its own
    private def show_save_dialog(options : DialogOptions) : String?
      panel = ObjC.send(Pointer(Void), ObjC.class("NSSavePanel"), "savePanel")
      setup_panel(panel, options, save: true)
      return unless run_panel(panel)

      url_path(ObjC.send(Pointer(Void), panel, "URL"))
    end

    private def setup_panel(panel : Void*, options : DialogOptions, save : Bool)
      ObjC.send(Nil, panel, "setCanCreateDirectories:", YES)
      # the title bar of panels is hidden since macOS 11, the message shows above the files
      options.title.try { |title| ObjC.send(Nil, panel, "setMessage:", ObjC.string(title)) }

      directory, name = options.start
      if directory
        url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "fileURLWithPath:", ObjC.string(directory))
        ObjC.send(Nil, panel, "setDirectoryURL:", url)
      end
      ObjC.send(Nil, panel, "setNameFieldStringValue:", ObjC.string(name)) if save && name

      # no filter menu, allow the extensions of every filter
      extensions = options.filters.flat_map(&.extensions).uniq!
      return if extensions.empty?
      ut_type = ObjC.class("UTType")
      types = extensions.map { |ext| ObjC.send(Pointer(Void), ut_type, "typeWithFilenameExtension:", ObjC.string(ext)) }
      ObjC.send(Nil, panel, "setAllowedContentTypes:", ObjC.array(types))
    end

    # app modal, `runModal` returns once the panel is closed
    private def run_panel(panel : Void*) : Bool
      ok = ObjC.send(Int64, panel, "runModal") == NS_MODAL_RESPONSE_OK
      ObjC.send(Nil, @handle, "makeKeyAndOrderFront:", Pointer(Void).null)
      ok
    end

    private def url_path(url : Void*) : String?
      ObjC.to_s(ObjC.send(Pointer(Void), url, "path")) unless url.null?
    end

    def open_url(url : String)
      ns_url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "URLWithString:", ObjC.string(url))
      raise "invalid url '#{url}'" if ns_url.null?

      workspace = ObjC.send(Pointer(Void), ObjC.class("NSWorkspace"), "sharedWorkspace")
      raise "could not open '#{url}'" if ObjC.send(UInt8, workspace, "openURL:", ns_url) == 0
    end
  end
end
