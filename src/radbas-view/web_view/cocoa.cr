require "uri"
require "../platform/cocoa"

module RadbasView
  # :nodoc:
  #
  # NSWindow with a WKWebView in a container view (the inspector docks next
  # to it). Platform API calls follow webview/webview's cocoa_webkit.hh (MIT
  # License).
  class WebView
    # titled, closable, miniaturizable, resizable
    private STYLE_MASK                = 0b1111_u64
    private BACKING_STORE_BUFFERED    =      2_u64
    private VIEW_WIDTH_HEIGHT_SIZABLE = 2_u64 | 16_u64
    private INJECT_AT_DOCUMENT_START  = 0_i64
    private WINDOW_ABOVE              = 1_i64

    # NSWindow*
    getter window : Void* = Pointer(Void).null
    # WKWebView*
    protected getter browser : Void* = Pointer(Void).null

    # Called instead of AppKit's `zoom:` (Option + green button, a double
    # click on the native title bar), see `NativeWindow#maximize`.
    property on_zoom : Proc(Nil)?

    # The first click in a window that isn't key also reaches the page (a
    # `data-window-drag` handle drags at once), see `NativeWindow#first_mouse=`.
    # WKWebView's own `acceptsFirstMouse:` says no except over selected text.
    property? first_mouse = true

    # the window stays above it, see `show`
    @owner : WebView?
    @window_delegate : Void* = Pointer(Void).null
    @container : Void* = Pointer(Void).null
    @configuration : Void* = Pointer(Void).null
    # WKUserContentController*
    @manager : Void* = Pointer(Void).null
    @script_handler : Void* = Pointer(Void).null
    @scheme_handler : Void* = Pointer(Void).null
    @navigation_delegate : Void* = Pointer(Void).null

    def initialize(title : String, debug : Bool, state_dir : Path, @owner : WebView? = nil)
      WebView.define_classes

      # hidden until `show`, `size=` sets the real size
      frame = LibObjC::NSRect.new(size: LibObjC::NSSize.new(width: 800, height: 600))
      @window = LibObjC.msg_send_window(ObjC.send(Pointer(Void), ObjC.class("NSWindow"), "alloc"),
        LibObjC.sel_registerName("initWithContentRect:styleMask:backing:defer:"),
        frame, STYLE_MASK, BACKING_STORE_BUFFERED, ObjC::NO)
      raise Error.new("can't create the window") if @window.null?
      ObjC.send(Nil, @window, "setReleasedWhenClosed:", ObjC::NO)
      ObjC.send(Nil, @window, "setTitle:", ObjC.string(title))
      @window_delegate = ObjC.new("RadbasWindowDelegate")
      ObjC.send(Nil, @window, "setDelegate:", @window_delegate)

      @configuration = ObjC.new("WKWebViewConfiguration")
      @scheme_handler = ObjC.new("RadbasSchemeHandler")
      ObjC.send(Nil, @configuration, "setURLSchemeHandler:forURLScheme:", @scheme_handler, ObjC.string(SCHEME))
      @manager = ObjC.retain(ObjC.send(Pointer(Void), @configuration, "userContentController"))
      @script_handler = ObjC.new("RadbasScriptHandler")
      ObjC.send(Nil, @manager, "addScriptMessageHandler:name:", @script_handler, ObjC.string(HANDLER))

      # private WKPreferences keys, KVC finds them
      preferences = ObjC.send(Pointer(Void), @configuration, "preferences")
      prefer = ->(key : String) { ObjC.send(Nil, preferences, "setValue:forKey:", ObjC.bool(true), ObjC.string(key)) }
      prefer.call("javaScriptCanAccessClipboard")
      prefer.call("DOMPasteAllowed")
      prefer.call("developerExtrasEnabled") if debug

      # the content view, the inspector shrinks the web view inside it when it docks
      @container = ObjC.new("NSView")
      ObjC.send(Nil, @window, "setContentView:", @container)
      @browser = LibObjC.msg_send_frame(ObjC.send(Pointer(Void), ObjC.class("RadbasWebView"), "alloc"),
        LibObjC.sel_registerName("initWithFrame:configuration:"), ObjC.rect(@container, "bounds"), @configuration)
      raise Error.new("can't create the web view") if @browser.null?
      ObjC.send(Nil, @browser, "setAutoresizingMask:", VIEW_WIDTH_HEIGHT_SIZABLE)
      @navigation_delegate = ObjC.new("RadbasNavigationDelegate")
      ObjC.send(Nil, @browser, "setNavigationDelegate:", @navigation_delegate)
      ObjC.send(Nil, @container, "addSubview:", @browser)
      # Safari's Develop menu (macOS 13.3+)
      ObjC.send(Nil, @browser, "setInspectable:", ObjC::YES) if debug && ObjC.responds?(@browser, "setInspectable:")
      ObjC.send(UInt8, @window, "makeFirstResponder:", @browser)
      # what the delegates and handlers get, see `define_classes`
      {@window, @browser, @manager}.each { |native| track(native) }

      add_init_script(WebView.bridge(POST, ORIGIN))
    end

    # in an `.app` bundle (otherwise a plain binary, e.g. `crystal run`)
    protected def self.bundled? : Bool
      bundle = ObjC.send(Pointer(Void), ObjC.class("NSBundle"), "mainBundle")
      path = ObjC.send(Pointer(Void), bundle, "bundlePath")
      ObjC.send(UInt8, path, "hasSuffix:", ObjC.string(".app")) != 0
    end

    # Our delegate and handler classes. Their methods run inside AppKit and
    # WebKit, nothing may raise out of them. They find their view with
    # `find`, by the window, web view or content controller they get.
    protected def self.define_classes : Nil
      ObjC.define_class("RadbasWindowDelegate", "NSObject", {"NSWindowDelegate"}) do |cls|
        # close button, Cmd+W
        should_close = ->(_self : Void*, _cmd : Void*, sender : Void*) : UInt8 {
          WebView.find(sender).try(&.close_requested) ? ObjC::YES : ObjC::NO
        }
        will_close = ->(_self : Void*, _cmd : Void*, notification : Void*) {
          WebView.find(ObjC.send(Pointer(Void), notification, "object")).try &.closed
          nil
        }
        became_key = ->(_self : Void*, _cmd : Void*, notification : Void*) {
          WebView.find(ObjC.send(Pointer(Void), notification, "object")).try &.focused
          nil
        }
        # the NSRect argument (the frame AppKit would zoom to) is left out
        should_zoom = ->(_self : Void*, _cmd : Void*, window : Void*) : UInt8 {
          WebView.find(window).try(&.zoom_requested) == false ? ObjC::NO : ObjC::YES
        }
        ObjC.add_method(cls, "windowShouldClose:", should_close, "c@:@")
        ObjC.add_method(cls, "windowShouldZoom:toFrame:", should_zoom, "c@:@{CGRect={CGPoint=dd}{CGSize=dd}}")
        ObjC.add_method(cls, "windowWillClose:", will_close, "v@:@")
        ObjC.add_method(cls, "windowDidBecomeKey:", became_key, "v@:@")
      end

      ObjC.define_class("RadbasWebView", "WKWebView") do |cls|
        # asked on a mouse down in a window that isn't key, see `first_mouse?`
        first_mouse = ->(this : Void*, _cmd : Void*, event : Void*) : UInt8 {
          begin
            if WebView.find(this).try(&.first_mouse?)
              ObjC::YES
            else
              ObjC.send_super(UInt8, this, "WKWebView", "acceptsFirstMouse:", event)
            end
          rescue
            ObjC::NO
          end
        }
        ObjC.add_method(cls, "acceptsFirstMouse:", first_mouse, "c@:@")
      end

      ObjC.define_class("RadbasScriptHandler", "NSObject", {"WKScriptMessageHandler"}) do |cls|
        received = ->(_self : Void*, _cmd : Void*, controller : Void*, message : Void*) {
          ObjC.autoreleasepool { WebView.find(controller).try &.script_message(message) }
          nil
        }
        ObjC.add_method(cls, "userContentController:didReceiveScriptMessage:", received, "v@:@@")
      end

      ObjC.define_class("RadbasNavigationDelegate", "NSObject", {"WKNavigationDelegate"}) do |cls|
        terminated = ->(_self : Void*, _cmd : Void*, web_view : Void*) {
          WebView.find(web_view).try &.process_gone(true, "the web content process ended")
          nil
        }
        ObjC.add_method(cls, "webViewWebContentProcessDidTerminate:", terminated, "v@:@")
      end

      ObjC.define_class("RadbasSchemeHandler", "NSObject", {"WKURLSchemeHandler"}) do |cls|
        start = ->(_self : Void*, _cmd : Void*, web_view : Void*, task : Void*) {
          ObjC.autoreleasepool { WebView.start_task(WebView.find(web_view), task) }
          nil
        }
        # the page is gone or aborted a call
        stop = ->(_self : Void*, _cmd : Void*, web_view : Void*, task : Void*) {
          ObjC.autoreleasepool { WebView.find(web_view).try &.stop_task(task) }
          nil
        }
        ObjC.add_method(cls, "webView:startURLSchemeTask:", start, "v@:@@")
        ObjC.add_method(cls, "webView:stopURLSchemeTask:", stop, "v@:@@")
      end
    end

    # :nodoc: true if AppKit may zoom, otherwise `on_zoom` does
    protected def zoom_requested : Bool
      handler = @on_zoom || return true
      handler.call
      false
    rescue ex
      Log.error(exception: ex) { "zoom failed" } rescue nil
      false
    end

    # what the page posted, `receive` checks where from
    protected def script_message(message : Void*) : Nil
      body = ObjC.send(Pointer(Void), message, "body")
      # anything but a string isn't from `__call`
      return if body.null? || ObjC.send(UInt8, body, "isKindOfClass:", ObjC.class("NSString")) == 0
      frame = ObjC.send(Pointer(Void), message, "frameInfo")
      request = ObjC.send(Pointer(Void), frame, "request")
      url = ObjC.send(Pointer(Void), request, "URL")
      source = url.null? ? nil : ObjC.to_s(ObjC.send(Pointer(Void), url, "absoluteString"))
      receive(ObjC.to_s(body) || "", source || "")
    rescue ex
      Log.error(exception: ex) { "can't read a script message" } rescue nil
    end

    # A `radbas:` request (WKURLSchemeTask) of *view*'s page, which may be
    # closed already (nil): a task that was started has to get a response.
    protected def self.start_task(view : WebView?, task : Void*) : Nil
      if view
        view.start_task(task)
      else
        send_response(task, Resource.text(410, "the window is closed"))
      end
    rescue ex
      Log.error(exception: ex) { "can't answer a #{SCHEME}: request" } rescue nil
    end

    # a `radbas:` request (WKURLSchemeTask): answered right away, or kept
    # (retained) until `complete` if it's a call
    protected def start_task(task : Void*) : Nil
      ObjC.retain(task)
      request = ObjC.send(Pointer(Void), task, "request")
      url = ObjC.send(Pointer(Void), request, "URL")
      # the raw path, `answer` decodes it (NSURL's `path` would already have)
      address = url.null? ? nil : ObjC.to_s(ObjC.send(Pointer(Void), url, "absoluteString"))
      method = ObjC.to_s(ObjC.send(Pointer(Void), request, "HTTPMethod")) || "GET"
      resource = answer(address.try { |value| URI.parse(value).path } || "", method, task) do
        page = ObjC.send(Pointer(Void), request, "mainDocumentURL")
        source = page.null? ? nil : ObjC.to_s(ObjC.send(Pointer(Void), page, "absoluteString"))
        {source, header(request, "Content-Type"), WebView.request_body(request)}
      end
      return unless resource
      begin
        WebView.send_response(task, resource)
      ensure
        ObjC.release(task)
      end
    rescue ex
      Log.error(exception: ex) { "can't answer a #{SCHEME}: request" } rescue nil
    end

    protected def stop_task(task : Void*) : Nil
      # a task WebKit stopped must not get a response any more
      ObjC.release(task) if stopped(task)
    end

    private def complete(task : Void*, resource : Resource?) : Nil
      ObjC.autoreleasepool { WebView.send_response(task, resource) if resource }
    ensure
      ObjC.release(task)
    end

    private def header(request : Void*, name : String) : String?
      value = ObjC.send(Pointer(Void), request, "valueForHTTPHeaderField:", ObjC.string(name))
      ObjC.to_s(value) unless value.null?
    end

    # NSURLRequest's body: `HTTPBody`, or read from `HTTPBodyStream`
    protected def self.request_body(request : Void*) : Bytes
      data = ObjC.send(Pointer(Void), request, "HTTPBody")
      unless data.null?
        size = ObjC.send(UInt64, data, "length")
        return Bytes.empty if size == 0
        return Bytes.new(ObjC.send(Pointer(UInt8), data, "bytes"), size).dup
      end
      stream = ObjC.send(Pointer(Void), request, "HTTPBodyStream")
      return Bytes.empty if stream.null?
      ObjC.send(Nil, stream, "open")
      begin
        WebView.read_body do |buffer|
          ObjC.send(Int64, stream, "read:maxLength:", buffer.to_unsafe, buffer.size.to_u64)
        end
      ensure
        ObjC.send(Nil, stream, "close")
      end
    end

    protected def self.send_response(task : Void*, resource : Resource) : Nil
      url = ObjC.send(Pointer(Void), ObjC.send(Pointer(Void), task, "request"), "URL")
      body = resource.body
      headers = ObjC.send(Pointer(Void), ObjC.class("NSMutableDictionary"), "dictionary")
      fields = resource.header_fields
      fields["Content-Length"] = body.size.to_s
      fields.each do |name, value|
        ObjC.send(Nil, headers, "setObject:forKey:", ObjC.string(value), ObjC.string(name))
      end
      response = ObjC.send(Pointer(Void), ObjC.send(Pointer(Void), ObjC.class("NSHTTPURLResponse"), "alloc"),
        "initWithURL:statusCode:HTTPVersion:headerFields:", url, resource.status.to_i64, ObjC.string("HTTP/1.1"), headers)
      ObjC.send(Nil, task, "didReceiveResponse:", response)
      ObjC.release(response)
      data = ObjC.send(Pointer(Void), ObjC.class("NSData"), "dataWithBytes:length:", body.to_unsafe.as(Void*), body.size.to_u64)
      ObjC.send(Nil, task, "didReceiveData:", data)
      ObjC.send(Nil, task, "didFinish")
    end

    # WKWebView paints opaque white until the page has painted, and around its
    # last frame while a resize renders. Without its own background the
    # window's shows through instead, see `NativeWindow#background=`.
    def background=(rgb : RGB)
      # KVC resolves the key to the private `_setDrawsBackground:`, an unknown key raises
      if ObjC.responds?(@browser, "_setDrawsBackground:")
        ObjC.send(Nil, @browser, "setValue:forKey:", ObjC.bool(false), ObjC.string("drawsBackground"))
      end

      # rubber band / overscroll area (macOS 12+)
      if ObjC.responds?(@browser, "setUnderPageBackgroundColor:")
        ObjC.send(Nil, @browser, "setUnderPageBackgroundColor:", ObjC.color(rgb))
      end
    end

    # WKWebView has no zoom shortcuts, and pinch only zooms with
    # `allowsMagnification`, which is off by default
    def disable_zoom : Nil
    end

    def min_size=(size : {Int32, Int32})
      ObjC.send(Nil, @window, "setContentMinSize:", size[0].to_f, size[1].to_f)
    end

    # The page's size in points.
    def size=(size : {Int32, Int32})
      ObjC.send(Nil, @window, "setContentSize:", size[0].to_f, size[1].to_f)
      # `NativeWindow#placement=` moves it where it was last time
      ObjC.send(Nil, @window, "center") unless visible?
    end

    private def visible? : Bool
      ObjC.send(UInt8, @window, "isVisible") != 0
    end

    # Runs *js* in every page at document start, before its own scripts.
    # Call before `load`.
    def add_init_script(js : String) : Nil
      script = ObjC.send(Pointer(Void), ObjC.send(Pointer(Void), ObjC.class("WKUserScript"), "alloc"),
        "initWithSource:injectionTime:forMainFrameOnly:", ObjC.string(js), INJECT_AT_DOCUMENT_START, ObjC::YES)
      ObjC.send(Nil, @manager, "addUserScript:", script)
      ObjC.release(script)
    end

    private def reload : Nil
      ObjC.send(Pointer(Void), @browser, "reload")
    end

    private def navigate(url : String) : Nil
      ObjC.autoreleasepool do
        ns_url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "URLWithString:", ObjC.string(url))
        raise Error.new("invalid URL #{url}") if ns_url.null?
        request = ObjC.send(Pointer(Void), ObjC.class("NSURLRequest"), "requestWithURL:", ns_url)
        ObjC.send(Pointer(Void), @browser, "loadRequest:", request)
      end
    end

    # Runs *js* in the page, the result is ignored. UI thread only.
    def eval(js : String) : Nil
      return if !loaded? || @browser.null?
      ObjC.autoreleasepool do
        ObjC.send(Nil, @browser, "evaluateJavaScript:completionHandler:", ObjC.string(js), Pointer(Void).null)
      end
    end

    def show : Nil
      # a child window moves with its owner and stays above it; added only
      # now, `addChildWindow:` would show it
      if (owner = @owner) && !owner.closed?
        ObjC.send(Nil, owner.window, "addChildWindow:ordered:", @window, WINDOW_ABOVE)
      end
      ObjC.send(Nil, @window, "makeKeyAndOrderFront:", Pointer(Void).null)
      # Launch Services activates a bundle, a plain binary started from a
      # terminal would open behind it
      ObjC.send(Nil, ObjC.app, "activateIgnoringOtherApps:", ObjC::YES) unless WebView.bundled?
    end

    def focus : Nil
      ObjC.send(Nil, @window, "makeKeyAndOrderFront:", Pointer(Void).null)
      ObjC.send(Nil, ObjC.app, "activateIgnoringOtherApps:", ObjC::YES)
    end

    # `windowWillClose:` calls `closed`
    private def destroy_window : Nil
      ObjC.autoreleasepool { ObjC.send(Nil, @window, "close") }
    end

    # Called from `windowWillClose:`, while AppKit is still closing the
    # window: the objects are released on the next loop iteration. The
    # delegates don't find the view any more already.
    private def release : Nil
      window, browser, manager = @window, @browser, @manager
      objects = {@browser, @container, @script_handler, @manager, @scheme_handler, @configuration,
                 @navigation_delegate, @window_delegate, @window}
      # `eval` from a block dispatched before does nothing
      @browser = @window = Pointer(Void).null
      dispatch do
        ObjC.autoreleasepool do
          ObjC.send(Nil, window, "setDelegate:", Pointer(Void).null)
          ObjC.send(Nil, browser, "setNavigationDelegate:", Pointer(Void).null)
          ObjC.send(Nil, manager, "removeScriptMessageHandlerForName:", ObjC.string(HANDLER))
          ObjC.send(Nil, browser, "removeFromSuperview")
          parent = ObjC.send(Pointer(Void), window, "parentWindow")
          ObjC.send(Nil, parent, "removeChildWindow:", window) unless parent.null?
          objects.each { |object| ObjC.release(object) }
        end
      end
    end
  end
end
