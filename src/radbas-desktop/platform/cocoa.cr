module Radbas::Desktop
  # Objective-C runtime, AppKit, WebKit and the CoreFoundation run loop.
  #
  # `ObjC.send` calls objc_msgSend through a proc, which gets no C ABI lowering
  # for structs. NSPoint and NSSize (two doubles) are passed as two Float64
  # instead, which matches the C ABI on arm64 and x86_64. Calls that pass or
  # return an NSRect go through the typed funs below, which Crystal lowers like
  # C does. They are linker aliases of objc_msgSend (one symbol can only be
  # declared once); x86_64 returns large structs through objc_msgSend_stret.
  @[Link("objc")]
  @[Link(framework: "AppKit")]
  @[Link(framework: "WebKit")]
  # UTType for the dialog filters
  @[Link(framework: "UniformTypeIdentifiers")]
  @[Link(ldflags: "-Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_window -Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_frame -Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_set_frame")]
  {% if flag?(:x86_64) %}
    @[Link(ldflags: "-Wl,-alias,_objc_msgSend_stret,_radbas_objc_msgSend_rect")]
  {% else %}
    @[Link(ldflags: "-Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_rect")]
  {% end %}
  lib LibObjC
    struct NSPoint
      x : Float64
      y : Float64
    end

    struct NSSize
      width : Float64
      height : Float64
    end

    struct NSRect
      origin : NSPoint
      size : NSSize
    end

    fun objc_getClass(name : LibC::Char*) : Void*
    fun objc_lookUpClass(name : LibC::Char*) : Void*
    fun objc_allocateClassPair(superclass : Void*, name : LibC::Char*, extra_bytes : LibC::SizeT) : Void*
    fun objc_registerClassPair(cls : Void*) : Void
    fun objc_getProtocol(name : LibC::Char*) : Void*
    fun class_addProtocol(cls : Void*, protocol : Void*) : UInt8
    fun class_addMethod(cls : Void*, name : Void*, imp : Void*, types : LibC::Char*) : UInt8
    fun sel_registerName(name : LibC::Char*) : Void*
    fun objc_autoreleasePoolPush : Void*
    fun objc_autoreleasePoolPop(pool : Void*) : Void
    # not variadic on arm64: only call it through `ObjC.send` with the exact
    # prototype of the target method
    fun objc_msgSend : Void
    # the same for a superclass's method, see `ObjC.send_super`
    fun objc_msgSendSuper : Void

    # `struct objc_super`
    struct ObjCSuper
      receiver : Void*
      super_class : Void*
    end

    # `initWithContentRect:styleMask:backing:defer:`
    fun msg_send_window = radbas_objc_msgSend_window(receiver : Void*, selector : Void*, rect : NSRect,
                                                     style : UInt64, backing : UInt64, defer : UInt8) : Void*
    # `initWithFrame:configuration:`
    fun msg_send_frame = radbas_objc_msgSend_frame(receiver : Void*, selector : Void*, rect : NSRect,
                                                   object : Void*) : Void*
    # `setFrame:display:`
    fun msg_send_set_frame = radbas_objc_msgSend_set_frame(receiver : Void*, selector : Void*, rect : NSRect,
                                                           display : UInt8) : Void
    # a getter returning an NSRect (`frame`, `bounds`)
    fun msg_send_rect = radbas_objc_msgSend_rect(receiver : Void*, selector : Void*) : NSRect
  end

  # the run loop source behind `WebView#dispatch`
  @[Link(framework: "CoreFoundation")]
  lib LibCF
    # CFRunLoopSourceContext, version 0
    struct RunLoopSourceContext
      version : LibC::Long
      info : Void*
      retain : Void*
      release : Void*
      copy_description : Void*
      equal : Void*
      hash : Void*
      schedule : Void*
      cancel : Void*
      perform : Void* -> Void
    end

    # includes the default mode, event tracking (live resize, menus) and
    # NSModalPanelRunLoopMode (dialogs)
    $kCFRunLoopCommonModes : Void*

    fun CFRunLoopGetMain : Void*
    fun CFRunLoopWakeUp(run_loop : Void*) : Void
    fun CFRunLoopSourceCreate(allocator : Void*, order : LibC::Long, context : RunLoopSourceContext*) : Void*
    fun CFRunLoopAddSource(run_loop : Void*, source : Void*, mode : Void*) : Void
    fun CFRunLoopSourceSignal(source : Void*) : Void
    fun CFRunLoopSourceInvalidate(source : Void*) : Void
  end

  # :nodoc:
  module ObjC
    # BOOL is `bool` on arm64 and `signed char` on x86_64, UInt8 fits both
    YES = 1_u8
    NO  = 0_u8

    # NSApplicationActivationPolicyRegular: Dock icon and menu bar
    ACTIVATION_POLICY_REGULAR = 0_i64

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

    # `[super selector]` from a method of a class we defined: *superclass*'s
    # implementation, called on *receiver*, see `send`
    def self.send_super(ret : R.class, receiver : Void*, superclass : String, selector : String, *args : *T) : R forall R, T
      sup = LibObjC::ObjCSuper.new(receiver: receiver, super_class: self.class(superclass))
      {% begin %}
        fn = Proc(LibObjC::ObjCSuper*, Void*, {% for t in T.type_vars %} {{ t }}, {% end %} R).new(
          (->LibObjC.objc_msgSendSuper).pointer, Pointer(Void).null
        )
        fn.call(pointerof(sup), LibObjC.sel_registerName(selector), *args)
      {% end %}
    end

    def self.responds?(receiver : Void*, selector : String) : Bool
      send(UInt8, receiver, "respondsToSelector:", LibObjC.sel_registerName(selector)) != 0
    end

    def self.class(name : String) : Void*
      LibObjC.objc_getClass(name)
    end

    # `[[name alloc] init]`, owned by the caller
    def self.new(name : String) : Void*
      send(Pointer(Void), self.class(name), "new")
    end

    def self.release(object : Void*) : Nil
      send(Nil, object, "release") unless object.null?
    end

    def self.retain(object : Void*) : Void*
      send(Pointer(Void), object, "retain") unless object.null?
      object
    end

    # autoreleased NSString
    def self.string(value : String) : Void*
      send(Pointer(Void), self.class("NSString"), "stringWithUTF8String:", value.to_unsafe)
    end

    def self.to_s(ns_string : Void*) : String?
      String.new(send(Pointer(UInt8), ns_string, "UTF8String")) unless ns_string.null?
    end

    # autoreleased NSNumber
    def self.bool(value : Bool) : Void*
      send(Pointer(Void), self.class("NSNumber"), "numberWithBool:", value ? YES : NO)
    end

    # autoreleased NSColor, sRGB, opaque
    def self.color(rgb : {UInt8, UInt8, UInt8}) : Void*
      r, g, b = rgb
      send(Pointer(Void), self.class("NSColor"), "colorWithSRGBRed:green:blue:alpha:", r / 255.0, g / 255.0, b / 255.0, 1.0)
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

    # `[receiver selector]` for a getter returning an NSRect
    def self.rect(receiver : Void*, selector : String) : LibObjC::NSRect
      LibObjC.msg_send_rect(receiver, LibObjC.sel_registerName(selector))
    end

    # The class *name*, defined on first use: a subclass of *superclass*
    # conforming to the *protocols* the runtime knows. The block adds the
    # methods with `add_method`.
    def self.define_class(name : String, superclass : String, protocols : Enumerable(String) = [] of String, & : Void* ->) : Void*
      existing = LibObjC.objc_lookUpClass(name)
      return existing unless existing.null?

      cls = LibObjC.objc_allocateClassPair(self.class(superclass), name, 0)
      raise "can't define the Objective-C class #{name}" if cls.null?
      # protocols only exist at runtime once something in the process uses
      # them (e.g. WKScriptMessageHandler doesn't), WebKit doesn't check
      protocols.each do |protocol_name|
        protocol = LibObjC.objc_getProtocol(protocol_name)
        LibObjC.class_addProtocol(cls, protocol) unless protocol.null?
      end
      yield cls
      LibObjC.objc_registerClassPair(cls)
      cls
    end

    # *imp* must not be a closure, *types* is the method's type encoding
    # (e.g. `"v@:@"` for `- (void)foo:(id)bar`).
    def self.add_method(cls : Void*, selector : String, imp : Proc, types : String) : Nil
      LibObjC.class_addMethod(cls, LibObjC.sel_registerName(selector), imp.pointer, types)
    end

    # Objects autoreleased in the block are released when it ends.
    def self.autoreleasepool(&)
      pool = LibObjC.objc_autoreleasePoolPush
      begin
        yield
      ensure
        LibObjC.objc_autoreleasePoolPop(pool)
      end
    end
  end
end
