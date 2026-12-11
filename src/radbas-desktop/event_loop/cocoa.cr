require "../platform/cocoa"

module Radbas::Desktop
  # :nodoc:
  #
  # `[NSApp run]` with the app delegate and a run loop source for `wake`.
  class EventLoop
    private TERMINATE_CANCEL          =  0_u64
    private EVENT_APPLICATION_DEFINED = 15_u64
    private NS_ALERT_STYLE_CRITICAL   =  2_u64

    @app_delegate : Void* = Pointer(Void).null
    # what the setup (the first windows included) autoreleases, until `run`
    @setup_pool : Void* = Pointer(Void).null
    # CFRunLoopSourceRef, see `wake`
    @wake_source : Void* = Pointer(Void).null

    def initialize
      @setup_pool = LibObjC.objc_autoreleasePoolPush
      EventLoop.define_classes

      app = ObjC.app
      @app_delegate = ObjC.new("RadbasAppDelegate")
      ObjC.send(Nil, app, "setDelegate:", @app_delegate)
      # an app bundle gets the Dock icon and menu bar from Launch Services, a
      # plain binary has to ask for them
      ObjC.send(UInt8, app, "setActivationPolicy:", ObjC::ACTIVATION_POLICY_REGULAR) unless WebView.bundled?
      ObjC.send(Nil, app, "finishLaunching")
      add_wake_source
    rescue ex
      pop_setup_pool
      raise ex
    end

    # The app delegate. Its methods run inside AppKit, nothing may raise
    # out of them; they find the loop in `@@instance`.
    protected def self.define_classes : Nil
      ObjC.define_class("RadbasAppDelegate", "NSResponder", {"NSApplicationDelegate"}) do |cls|
        # Cmd+Q, Dock "Quit", logout: cancelled, `on_quit_request` closes the
        # windows and `terminate` ends `run` instead of AppKit calling exit()
        # (this also cancels a logout)
        should_terminate = ->(_self : Void*, _cmd : Void*, _sender : Void*) : UInt64 {
          EventLoop.instance?.try &.quit_requested
          TERMINATE_CANCEL
        }
        ObjC.add_method(cls, "applicationShouldTerminate:", should_terminate, "Q@:@")
        # a click on the Dock icon; AppKit does nothing more without a window
        reopen = ->(_self : Void*, _cmd : Void*, _sender : Void*, visible : UInt8) : UInt8 {
          EventLoop.instance?.try &.reopen if visible == 0
          ObjC::YES
        }
        ObjC.add_method(cls, "applicationShouldHandleReopen:hasVisibleWindows:", reopen, "c@:@c")
      end
    end

    # Runs the event loop until `terminate`.
    def run : Nil
      pop_setup_pool
      ObjC.send(Nil, ObjC.app, "run")
    end

    # Ends `run`, safe from any thread.
    def terminate : Nil
      dispatch do
        app = ObjC.app
        ObjC.send(Nil, app, "stop:", Pointer(Void).null)
        # `stop:` only takes effect after the next event
        event = ObjC.send(Pointer(Void), ObjC.class("NSEvent"),
          "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:",
          EVENT_APPLICATION_DEFINED, 0.0, 0.0, 0_u64, 0.0, 0_i64, Pointer(Void).null, 0_i16, 0_i64, 0_i64)
        ObjC.send(Nil, app, "postEvent:atStart:", event, ObjC::YES)
      end
    end

    def destroy : Nil
      pop_setup_pool
      # what's still dispatched (the windows' releases)
      ObjC.autoreleasepool { drain }
      @destroyed = true
      ObjC.autoreleasepool do
        ObjC.send(Nil, ObjC.app, "setDelegate:", Pointer(Void).null)
        ObjC.release(@app_delegate)
      end
      # Not released: a late `wake` from another thread may still signal
      # it, which does nothing once it's invalid. One per process.
      LibCF.CFRunLoopSourceInvalidate(@wake_source) unless @wake_source.null?
    end

    private def pop_setup_pool : Nil
      pool = @setup_pool
      return if pool.null?
      @setup_pool = Pointer(Void).null
      LibObjC.objc_autoreleasePoolPop(pool)
    end

    # A run loop source in the common modes, so `drain` also runs during
    # modal loops (dialogs), live resizes and menu tracking, and nests: a
    # dialog opened by a dispatched block doesn't hold up the blocks
    # dispatched while it's open (a main queue block would). The loop stays
    # in `@@instance`, so the callback doesn't need a pointer the GC can't see.
    private def add_wake_source : Nil
      context = LibCF::RunLoopSourceContext.new(perform: ->(_info : Void*) {
        ObjC.autoreleasepool { EventLoop.instance?.try &.drain }
        nil
      })
      @wake_source = LibCF.CFRunLoopSourceCreate(nil, 0, pointerof(context))
      raise Error.new("can't create the run loop source") if @wake_source.null?
      LibCF.CFRunLoopAddSource(LibCF.CFRunLoopGetMain, @wake_source, LibCF.kCFRunLoopCommonModes)
    end

    # Signal and wake are thread safe.
    private def wake : Nil
      LibCF.CFRunLoopSourceSignal(@wake_source)
      LibCF.CFRunLoopWakeUp(LibCF.CFRunLoopGetMain)
    end

    protected def self.app_id=(id : String)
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

    # Without a main menu Cmd+C / Cmd+V / Cmd+Q etc. do nothing: WKWebView gets
    # them through the Edit menu. Items with a nil target go to the first responder.
    def install_menu(app_name : String) : Nil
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
  end
end
