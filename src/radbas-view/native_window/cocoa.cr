require "../platform/cocoa"

module RadbasView
  class NativeWindow
    private NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW = 1_u64 << 15
    private NS_WINDOW_TITLE_HIDDEN                      = 1_u64

    private NS_MODAL_RESPONSE_OK = 1_i64

    private NS_ALERT_STYLE_CRITICAL = 2_u64

    # the frame before `maximize`
    @restore_frame : LibObjC::NSRect? = nil

    def initialize(@view : WebView)
      previous_def
      # AppKit's zoom goes through `maximize` / `restore` too
      @view.on_zoom = -> { toggle_maximize }
    end

    def self.app_id=(id : String)
    end

    def self.alert(title : String, message : String)
      app = ObjC.app
      # unbundled apps can't show windows otherwise
      ObjC.send(UInt8, app, "setActivationPolicy:", ObjC::ACTIVATION_POLICY_REGULAR)
      ObjC.send(Nil, app, "activateIgnoringOtherApps:", ObjC::YES)

      alert = ObjC.send(Pointer(Void), ObjC.class("NSAlert"), "new")
      ObjC.send(Nil, alert, "setAlertStyle:", NS_ALERT_STYLE_CRITICAL)
      ObjC.send(Nil, alert, "setMessageText:", ObjC.string(title))
      ObjC.send(Nil, alert, "setInformativeText:", ObjC.string(message))
      ObjC.send(Int64, alert, "runModal")
    end

    # Shows through the web view, which doesn't draw its own background
    # (`WebView#background=`).
    def background=(rgb : RGB)
      ObjC.send(Nil, @handle, "setBackgroundColor:", ObjC.color(rgb))
      @view.background = rgb
    end

    # Keeps the traffic lights and native resizing, the content extends below
    # a transparent title bar. The page keeps the size `WebView#size=` gave
    # it, the window loses the title bar's height.
    def frameless!
      return if @frameless
      @frameless = true

      size = ObjC.rect(ObjC.send(Pointer(Void), @handle, "contentView"), "frame").size
      mask = ObjC.send(UInt64, @handle, "styleMask")
      ObjC.send(Nil, @handle, "setStyleMask:", mask | NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW)
      ObjC.send(Nil, @handle, "setTitlebarAppearsTransparent:", ObjC::YES)
      ObjC.send(Nil, @handle, "setTitleVisibility:", NS_WINDOW_TITLE_HIDDEN)
      ObjC.send(Nil, @handle, "setContentSize:", size.width, size.height)
    end

    def drag
      app = ObjC.app
      event = ObjC.send(Pointer(Void), app, "currentEvent")
      ObjC.send(Nil, @handle, "performWindowDragWithEvent:", event) unless event.null?
    end

    def resize(edge : Edge)
      # native resize borders are kept in frameless mode
    end

    def minimize
      ObjC.send(Nil, @handle, "miniaturize:", Pointer(Void).null)
    end

    # Fills the screen (without menu bar and Dock), animated. Not `zoom:`: it
    # animates in a blocking loop, during which the web view's content process
    # can't deliver frames, so the page only gets its new size at the end. The
    # animator proxy animates from the run loop, the page resizes along.
    def maximize
      return if maximized?
      screen = ObjC.send(Pointer(Void), @handle, "screen")
      return if screen.null?
      @restore_frame = ObjC.rect(@handle, "frame")
      animate_frame(ObjC.rect(screen, "visibleFrame"))
    end

    # Back to the frame before `maximize`, see there. Without one (the window
    # was restored maximized), to 3/4 of the screen, centered.
    def restore
      return unless maximized?
      frame = @restore_frame || begin
        visible = ObjC.rect(ObjC.send(Pointer(Void), @handle, "screen"), "visibleFrame")
        width, height = visible.size.width * 0.75, visible.size.height * 0.75
        LibObjC::NSRect.new(
          origin: LibObjC::NSPoint.new(x: visible.origin.x + (visible.size.width - width) / 2,
            y: visible.origin.y + (visible.size.height - height) / 2),
          size: LibObjC::NSSize.new(width: width, height: height))
      end
      @restore_frame = nil
      animate_frame(frame)
    end

    private def animate_frame(frame : LibObjC::NSRect) : Nil
      animator = ObjC.send(Pointer(Void), @handle, "animator")
      LibObjC.msg_send_set_frame(animator, LibObjC.sel_registerName("setFrame:display:"), frame, ObjC::YES)
    end

    def maximized? : Bool
      ObjC.send(UInt8, @handle, "isZoomed") != 0
    end

    # from the app bundle, see bin/radbas-view
    def icon=(png : Bytes)
    end

    # NSWindow's own frame string, restored with `setFrameFromString:`
    def placement : String?
      ObjC.to_s(ObjC.send(Pointer(Void), @handle, "stringWithSavedFrame"))
    end

    # `setFrameFromString:` keeps the frame's place on its screen, but on the
    # screen the window is on, the main screen for a new one: a window closed
    # on another display would open on this one. While that display is there,
    # the frame is set as it was.
    def placement=(value : String)
      if frame = NativeWindow.saved_frame(value)
        LibObjC.msg_send_set_frame(@handle, LibObjC.sel_registerName("setFrame:display:"), frame, ObjC::NO)
      else
        ObjC.send(Nil, @handle, "setFrameFromString:", ObjC.string(value))
      end
    end

    # The frame in a `stringWithSavedFrame` string (the frame, then its
    # screen's visible frame), if a screen still contains that visible
    # frame's center and the frame overlaps the screen's visible frame.
    protected def self.saved_frame(value : String) : LibObjC::NSRect?
      numbers = value.split.compact_map(&.to_f?)
      return unless numbers.size == 8
      x, y, width, height, screen_x, screen_y, screen_width, screen_height = numbers
      center_x, center_y = screen_x + screen_width / 2, screen_y + screen_height / 2
      screens = ObjC.send(Pointer(Void), ObjC.class("NSScreen"), "screens")
      (0_u64...ObjC.send(UInt64, screens, "count")).each do |i|
        screen = ObjC.send(Pointer(Void), screens, "objectAtIndex:", i)
        bounds = ObjC.rect(screen, "frame")
        next unless bounds.origin.x <= center_x < bounds.origin.x + bounds.size.width &&
                    bounds.origin.y <= center_y < bounds.origin.y + bounds.size.height
        visible = ObjC.rect(screen, "visibleFrame")
        overlaps = x < visible.origin.x + visible.size.width && visible.origin.x < x + width &&
                   y < visible.origin.y + visible.size.height && visible.origin.y < y + height
        return unless overlaps
        return LibObjC::NSRect.new(origin: LibObjC::NSPoint.new(x: x, y: y),
          size: LibObjC::NSSize.new(width: width, height: height))
      end
      nil
    end

    # Without a main menu Cmd+C / Cmd+V / Cmd+Q etc. do nothing: WKWebView gets
    # them through the Edit menu. Items with a nil target go to the first responder.
    def self.install_menu(app_name : String)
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
    private def self.submenu(bar : Void*, title : String, items : Array({String, String, String}?))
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
      ObjC.send(Nil, panel, "setCanChooseFiles:", directory ? ObjC::NO : ObjC::YES)
      ObjC.send(Nil, panel, "setCanChooseDirectories:", directory ? ObjC::YES : ObjC::NO)
      ObjC.send(Nil, panel, "setAllowsMultipleSelection:", multiple ? ObjC::YES : ObjC::NO)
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
      ObjC.send(Nil, panel, "setCanCreateDirectories:", ObjC::YES)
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
