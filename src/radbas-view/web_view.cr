require "log"
require "mime"
require "uri"

module RadbasView
  # The native window with the web view in it (WebKitGTK, WKWebView,
  # WebView2), created hidden: configure it (see `NativeWindow`), then `show`.
  #
  # The page talks to Crystal through one channel: `__call(action, payload)`
  # (installed by `BRIDGE` before any page script) posts a string, which
  # arrives in the `on_message` block; `eval` answers.
  #
  # Layers: `platform/*` (C bindings) < `WebView` (window, browser, event
  # loop) < `NativeWindow` (window chrome, only through `window`) < `Api` and
  # the handlers < `App`.
  #
  # Platform files implement:
  #   initialize(title, debug, state_dir)  raises `Error`; *state_dir* is where
  #                       the web view may keep its profile (only WebView2 does)
  #   window              the native window (GtkWindow* / NSWindow* / HWND), for `NativeWindow`
  #   browser             the native web view (WebKitWebView* / WKWebView* / ICoreWebView2Controller*)
  #   ORIGIN              where `load` serves the page from, ends with `/`
  #   background=(rgb)    the web view's background until the page paints and around
  #                       its last frame while a resize renders
  #   disable_zoom        switch off the web view's own zoom (Ctrl + wheel, pinch)
  #   min_size=, size=, add_init_script, eval, show, run, terminate, destroy
  #   navigate(url)       private, open *url* in the web view
  #   wake                private, make the UI thread call `drain` soon, from any thread
  # and call `drain`, `receive` (what the page posted), `serve` (a request
  # to `ORIGIN`) and `close_requested` (the OS asks the window to close) from
  # their callbacks. Only on one platform: `on_zoom` (macOS, AppKit's zoom),
  # `show_maximized=` (Windows, `show` maximizes).
  class WebView
    class Error < Exception
    end

    alias RGB = {UInt8, UInt8, UInt8}

    Log = ::Log.for("webview")

    {% unless flag?(:windows) %}
      # WebKitGTK and WKWebView: the script message handler the page posts to
      private HANDLER = "radbas"
      private POST    = "(message) => window.webkit.messageHandlers.#{HANDLER}.postMessage(message)"
      # the page and its files are served from here, see `load`
      private SCHEME = "radbas"
      private ORIGIN = "#{SCHEME}://app/"
    {% end %}

    # Defines `__call` / `__reply`. `%{post}` is a JS function that sends a
    # string to Crystal.
    BRIDGE = <<-JS
      (() => {
        const post = %{post};
        const pending = new Map();
        // a reply still on its way from before a reload can't settle a call
        // of the new page
        let next = Math.floor(Math.random() * 2 ** 40);
        window.__call = (action, payload) => new Promise((resolve, reject) => {
          const id = ++next;
          pending.set(id, { resolve, reject });
          try {
            post(JSON.stringify({ id, action, payload }));
          }
          catch (err) {
            pending.delete(id);
            reject(err);
          }
        });
        window.__reply = (id, result) => {
          const call = pending.get(id);
          if (call) {
            pending.delete(id);
            call.resolve(result);
          }
        };
      })();
      JS

    # Procs to run on the UI thread. Only the first push after a `drain`
    # needs to wake the UI thread, later ones run in the same `drain`.
    class DispatchQueue
      @queue = Deque(Proc(Nil)).new
      @lock = Mutex.new

      # Adds *block*, true if the UI thread has to be woken.
      def push(block : Proc(Nil)) : Bool
        @lock.synchronize do
          @queue << block
          @queue.size == 1
        end
      end

      # Runs everything pushed so far, in order. Blocks pushed meanwhile run
      # in the next `drain`. Nothing raises out of it.
      def drain : Nil
        blocks = @lock.synchronize do
          taken = @queue
          @queue = Deque(Proc(Nil)).new
          taken
        end
        blocks.each do |block|
          block.call
        rescue ex
          Log.error(exception: ex) { "dispatched block failed" } rescue nil
        end
      end
    end

    # the same on every platform, `MIME` would ask the system first
    MIME.register(".html", "text/html")
    MIME.register(".js", "application/javascript")
    MIME.register(".mjs", "application/javascript")
    MIME.register(".css", "text/css")

    # A served file: HTTP status, MIME type (no parameters), body.
    record Resource, status : Int32, type : String, body : Bytes

    # Called instead of closing on the close button, Alt+F4, Cmd+W, Cmd+Q and
    # Dock "Quit". Has to quit via `terminate`. Without it the window closes
    # and `run` ends.
    property on_close_request : Proc(Nil)?

    @queue = DispatchQueue.new
    @on_message : Proc(String, Nil)?
    @files = {} of String => Bytes
    # pages from here may post messages, nil until `load` / `load_url`
    @origin : String? = nil

    # The script that defines `__call` for the page, see `BRIDGE`.
    def self.bridge(post : String) : String
      BRIDGE % {post: post}
    end

    # `scheme://host[:port]/` of *url*
    def self.origin(url : String) : String
      uri = URI.parse(url)
      port = uri.port.try { |number| ":#{number}" }
      "#{uri.scheme}://#{uri.host}#{port}/"
    end

    # What a request for *path* (URL path, percent-encoded, may start with
    # `/`) gets from *files*. `/` is `index.html`.
    def self.resource(files : Hash(String, Bytes), path : String) : Resource
      name = URI.decode(path).lchop('/')
      name = "index.html" if name.empty?
      if body = files[name]?
        type = MIME.from_filename(name, "application/octet-stream").partition(';')[0].strip
        Resource.new(200, type, body)
      else
        Resource.new(404, "text/plain", "#{name} not found".to_slice)
      end
    end

    # *block* gets every string the page posts, on the UI thread. Set it
    # before `load`.
    def on_message(&block : String ->) : Nil
      @on_message = block
    end

    # Shows `index.html` from *files* (see `Page`), served with the other
    # files from the app's own origin (`ORIGIN`).
    def load(files : Hash(String, Bytes)) : Nil
      @files = files
      open_page("#{ORIGIN}index.html")
    end

    # Shows *url* instead of the embedded page, e.g. the Vite dev server.
    # Pages from its origin may post messages.
    def load_url(url : String) : Nil
      open_page(url)
    end

    private def open_page(url : String) : Nil
      @origin = WebView.origin(url)
      navigate(url)
    end

    # something is loaded, `eval` has a page to run in
    protected def loaded? : Bool
      !@origin.nil?
    end

    # Runs *block* on the UI thread, soon. Safe to call from any thread,
    # nothing may raise out of *block* (it's logged).
    def dispatch(&block : ->) : Nil
      wake if @queue.push(block)
    end

    # :nodoc: platform code calls it on the UI thread after `wake`
    def drain : Nil
      @queue.drain
    end

    # Platform code calls it with what the page at *source* (its URL)
    # posted. Only the loaded page may talk to Crystal: anything the web view
    # navigates to can post too.
    protected def receive(message : String, source : String) : Nil
      origin = @origin
      unless origin && source.starts_with?(origin)
        Log.warn { "ignoring a message from #{source}" }
        return
      end
      @on_message.try &.call(message)
    rescue ex
      Log.error(exception: ex) { "message handler failed" } rescue nil
    end

    # Platform code calls it when the OS asks the window to close: true if it
    # may, otherwise `on_close_request` decides. Nothing raises out of it.
    protected def close_requested : Bool
      handler = @on_close_request || return true
      handler.call
      false
    rescue ex
      Log.error(exception: ex) { "close request failed, quitting" } rescue nil
      terminate rescue nil
      false
    end

    # Platform code calls it for a request to `ORIGIN` with the URL's
    # *path*, nothing raises out of it.
    protected def serve(path : String) : Resource
      resource = WebView.resource(@files, path)
      Log.warn { String.new(resource.body) } if resource.status == 404
      resource
    rescue ex
      Log.error(exception: ex) { "can't serve #{path}" } rescue nil
      Resource.new(500, "text/plain", "internal error".to_slice)
    end
  end
end

{% if flag?(:windows) %}
  require "./web_view/win32"
{% elsif flag?(:darwin) %}
  require "./web_view/cocoa"
{% elsif flag?(:linux) %}
  require "./web_view/gtk"
{% else %}
  {% raise "radbas-view: no web view for this platform" %}
{% end %}
