require "json"
require "webview"

module RadbasView
  # `WebView` on top of the webview shard, for the platforms without a native
  # implementation yet. webview shows the window right away, `show` does
  # nothing here.
  class WebView
    # webview's binding is only used to transport the string, its reply is ignored
    private POST = "(message) => window.__radbasPost(message)"

    # NSWindow* / GtkWindow* / HWND
    getter window : Void*
    # WKWebView* / WebKitWebView* / ICoreWebView2Controller*
    getter browser : Void*
    # :nodoc: the window WebView2 sits in, only used by the Win32 `NativeWindow`
    getter widget : Void*

    @view : Webview::Webview

    def initialize(title : String, debug : Bool)
      @view = begin
        Webview::Webview.new(debug, title)
      rescue ex : Webview::Error
        raise Error.new(ex.message, cause: ex)
      end
      @window = @view.window
      @browser = @view.native_handle(Webview::NativeHandleKind::BROWSER_CONTROLLER)
      @widget = @view.native_handle(Webview::NativeHandleKind::UI_WIDGET)
      @view.bind("__radbasPost", Webview::JSProc.new { |args| post(args) })
      add_init_script(WebView.bridge(POST))
    end

    def min_size=(size : {Int32, Int32})
      @view.size(size[0], size[1], Webview::SizeHints::MIN)
    end

    def size=(size : {Int32, Int32})
      @view.size(size[0], size[1], Webview::SizeHints::NONE)
    end

    # Runs *js* in every page at document start, before its own scripts.
    # Call before `html=`.
    def add_init_script(js : String) : Nil
      @view.init(js)
    end

    def html=(html : String)
      @view.html = html
    end

    # Runs *js* in the page, the result is ignored. UI thread only.
    def eval(js : String) : Nil
      @view.eval(js)
    end

    def show : Nil
    end

    # Runs the event loop until `terminate`.
    def run : Nil
      @view.run
    end

    # Ends `run`, safe from any thread.
    def terminate : Nil
      @view.terminate
    end

    def destroy : Nil
      @view.destroy
    end

    private def wake : Nil
      @view.dispatch { drain }
    end

    # runs inside webview's C callback, nothing may raise out of it
    private def post(args : Array(JSON::Any)) : JSON::Any
      if message = args[0]?.try(&.as_s?)
        receive(message)
      else
        Log.warn { "__radbasPost without a string" } rescue nil
      end
      JSON::Any.new(nil)
    rescue ex
      Log.error(exception: ex) { "__radbasPost failed" } rescue nil
      JSON::Any.new(nil)
    end
  end
end
