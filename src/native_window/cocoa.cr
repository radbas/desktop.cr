@[Link("objc")]
@[Link(framework: "AppKit")]
lib LibObjC
  fun objc_getClass(name : LibC::Char*) : Void*
  fun sel_registerName(name : LibC::Char*) : Void*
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

  def self.class(name : String) : Void*
    LibObjC.objc_getClass(name)
  end
end

class NativeWindow
  private NS_WINDOW_STYLE_MASK_FULL_SIZE_CONTENT_VIEW = 1_u64 << 15
  private NS_WINDOW_TITLE_HIDDEN                      = 1_u64

  # BOOL is `bool` on arm64 and `signed char` on x86_64, UInt8 fits both
  private YES = 1_u8

  def color=(rgb : RGB)
    r, g, b = rgb
    color = ObjC.send(Pointer(Void), ObjC.class("NSColor"), "colorWithSRGBRed:green:blue:alpha:",
      r / 255.0, g / 255.0, b / 255.0, 1.0)
    ObjC.send(Nil, @handle, "setBackgroundColor:", color)
  end

  # Keeps the traffic lights and native resizing, the content extends below
  # a transparent title bar. Must be called after `Webview#size`, which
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

  def open_url(url : String)
    string = ObjC.send(Pointer(Void), ObjC.class("NSString"), "stringWithUTF8String:", url.to_unsafe)
    ns_url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "URLWithString:", string)
    raise "invalid url '#{url}'" if ns_url.null?

    workspace = ObjC.send(Pointer(Void), ObjC.class("NSWorkspace"), "sharedWorkspace")
    raise "could not open '#{url}'" if ObjC.send(UInt8, workspace, "openURL:", ns_url) == 0
  end
end
