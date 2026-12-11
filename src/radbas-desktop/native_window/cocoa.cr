require "../platform/cocoa"

module Radbas::Desktop
  class NativeWindow
    private NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW = 1_u64 << 15
    private NS_WINDOW_STYLE_MASK_RESIZABLE              = 1_u64 << 3
    private NS_WINDOW_TITLE_HIDDEN                      = 1_u64
    # close, miniaturize, zoom (`NSWindowButton`)
    private NS_WINDOW_BUTTONS        = {0_u64, 1_u64, 2_u64}
    private NS_FLOATING_WINDOW_LEVEL = 3_i64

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
      hide_buttons
    end

    # Without the resizable style: no resize borders, the zoom button and
    # AppKit's zoom are off. Keeps the content size, like `frameless!`.
    def fixed_size!
      return if @fixed_size
      @fixed_size = true

      mask = ObjC.send(UInt64, @handle, "styleMask")
      ObjC.send(Nil, @handle, "setStyleMask:", mask & ~NS_WINDOW_STYLE_MASK_RESIZABLE)
      hide_buttons
    end

    # The floating level, like palettes: above normal windows, also those of
    # other apps while this one isn't active.
    def on_top!
      return if @on_top
      @on_top = true
      ObjC.send(Nil, @handle, "setLevel:", NS_FLOATING_WINDOW_LEVEL)
    end

    # Whether the first click in a window that isn't key also reaches the
    # page, see `WebView#first_mouse?`. AppKit's convention is that it only
    # makes the window key.
    def first_mouse=(value : Bool)
      @first_mouse = value
      @view.first_mouse = value
    end

    # A frameless window keeps the traffic lights for its native resizing,
    # see `frameless!`. A fixed-size one has nothing left to show them for,
    # like on the other platforms.
    private def hide_buttons : Nil
      return unless @frameless && @fixed_size
      NS_WINDOW_BUTTONS.each do |kind|
        button = ObjC.send(Pointer(Void), @handle, "standardWindowButton:", kind)
        ObjC.send(Nil, button, "setHidden:", ObjC::YES) unless button.null?
      end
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
      return if @fixed_size || maximized?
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

    # `isZoomed` is true for every window that can't be resized
    def maximized? : Bool
      return false if @fixed_size
      ObjC.send(UInt8, @handle, "isZoomed") != 0
    end

    # from the app bundle, see bin/radbas-desktop
    def icon=(png : Bytes)
    end

    # Centers the hidden window on the visible frame of *near*'s screen, or
    # of the main screen (NSWindow's `center` always takes that one). Sizes
    # are points on every screen, so the window keeps its size.
    def center_on(near : NativeWindow?)
      screen = near ? ObjC.send(Pointer(Void), near.handle, "screen") : Pointer(Void).null
      screen = ObjC.send(Pointer(Void), ObjC.class("NSScreen"), "mainScreen") if screen.null?
      return if screen.null?
      visible = ObjC.rect(screen, "visibleFrame")
      size = ObjC.rect(@handle, "frame").size
      # larger than the visible frame: its top left corner stays on it, the title bar reachable
      x = visible.origin.x + Math.max((visible.size.width - size.width) / 2, 0.0)
      top = visible.origin.y + visible.size.height - Math.max((visible.size.height - size.height) / 2, 0.0)
      ObjC.send(Nil, @handle, "setFrameTopLeftPoint:", x, top)
    end

    # NSWindow's own frame string, restored with `setFrameFromString:`
    def placement : String?
      ObjC.to_s(ObjC.send(Pointer(Void), @handle, "stringWithSavedFrame"))
    end

    # `setFrameFromString:` keeps the frame's place on its screen, but on the
    # screen the window is on, the main screen for a new one: a window closed
    # on another display would open on this one. While that display is there
    # (`NativeWindow.restored_frame`), the frame is set as it was.
    def placement=(value : String)
      return restore_position(value) if @fixed_size
      if frame = saved_frame(value)
        ns_frame = LibObjC::NSRect.new(origin: LibObjC::NSPoint.new(x: frame.x, y: frame.y),
          size: LibObjC::NSSize.new(width: frame.width, height: frame.height))
        LibObjC.msg_send_set_frame(@handle, LibObjC.sel_registerName("setFrame:display:"), ns_frame, ObjC::NO)
      else
        ObjC.send(Nil, @handle, "setFrameFromString:", ObjC.string(value))
      end
    end

    # A fixed-size window keeps its size: the saved frame's top left corner
    # (AppKit's y axis points up), while its display is there.
    private def restore_position(value : String) : Nil
      frame = saved_frame(value) || return
      ObjC.send(Nil, @handle, "setFrameTopLeftPoint:", frame.x, frame.y + frame.height)
    end

    # A `stringWithSavedFrame` string is the frame, then its screen's visible
    # frame.
    private def saved_frame(value : String) : Rect?
      numbers = value.split.compact_map(&.to_f?)
      return unless numbers.size == 8
      frame = Rect.new(numbers[0], numbers[1], numbers[2], numbers[3])
      screen = Rect.new(numbers[4], numbers[5], numbers[6], numbers[7])
      screens = ObjC.send(Pointer(Void), ObjC.class("NSScreen"), "screens")
      displays = (0_u64...ObjC.send(UInt64, screens, "count")).map do |i|
        ns_screen = ObjC.send(Pointer(Void), screens, "objectAtIndex:", i)
        {NativeWindow.rect(ObjC.rect(ns_screen, "frame")), NativeWindow.rect(ObjC.rect(ns_screen, "visibleFrame"))}
      end
      NativeWindow.restored_frame(frame, screen, displays)
    end

    protected def self.rect(rect : LibObjC::NSRect) : Rect
      Rect.new(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height)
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
  end
end
