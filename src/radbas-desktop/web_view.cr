require "http/status"
require "log"
require "mime"
require "uri"
require "./event_loop"

module Radbas::Desktop
  # A color as `{red, green, blue}`, e.g. the window background (`App.new`'s *color*).
  alias RGB = {UInt8, UInt8, UInt8}

  # :nodoc:
  #
  # What a call sends and a handler returns, on the wire: JSON text, or raw
  # bytes (an `ArrayBuffer` or typed array in the page).
  alias Body = String | Bytes

  # :nodoc:
  #
  # One native window with the web view in it (WebKitGTK, WKWebView,
  # WebView2), created hidden: configure it (see `NativeWindow`), then `show`,
  # or `show_when_ready` after `load`. There can be any number of them; they
  # all live in the process's `EventLoop`, which has to be started first.
  #
  # The page calls Crystal with `__call(action, payload)` (installed by
  # `BRIDGE` before any page script): it posts a string, which arrives in
  # the `on_message` block, and `eval` answers; or, from the embedded page,
  # with `fetch` to `ORIGIN` + `IPC_PATH` + id/action (or through shared
  # buffers on Windows), which arrives in the `on_request` block and is
  # answered with `finish`.
  #
  # Layers: `platform/*` (C bindings and the FFI helpers they need) <
  # `EventLoop` and `WebView` (event loop, window, browser) < `NativeWindow`
  # (window chrome, only through `window`) < `Api` and the handlers < `App`.
  #
  # Platform files implement:
  #   initialize(title, debug, state_dir, owner)  raises `Error`; *state_dir* is
  #                       where the web view may keep its profile (only WebView2
  #                       does); *owner*: the window stays above that one;
  #                       `track`s the native objects its callbacks get;
  #                       adds `WebView.bridge(POST, ORIGIN, shared)` as an init script
  #   window              the native window (GtkWindow* / NSWindow* / HWND), for `NativeWindow`
  #   browser             protected, the native web view (WebKitWebView* / WKWebView* /
  #                       ICoreWebView2Controller*), never used outside `WebView`
  #   POST                JS function that sends a string to Crystal
  #   ORIGIN              where `load` serves the page from, ends with `/`
  #                       (WebView2 only, the others share the one below)
  #   background=(rgb)    the web view's background until the page paints and around
  #                       its last frame while a resize renders
  #   disable_zoom        switch off the web view's own zoom (Ctrl + wheel, pinch)
  #   min_size=, size=, add_init_script, eval, show, focus
  #   navigate(url)       private, open *url* in the web view
  #   reload              private, load the page again (after its process crashed)
  #   destroy_window      private, destroy the native window, which ends in `closed`
  #   release             private, let go of the native objects once the window is gone
  #   complete(native, resource)  private, answer a call `answer` or `take_call`
  #                       deferred, or with nil only let go of it (UI thread)
  # and call `receive` (what the page posted), `answer` (a request to
  # `ORIGIN`), `stopped` (the page gave up on a call, where the web view
  # tells), `close_requested` (the OS asks the window to close), `closed`
  # (the native window is gone), `focused` (it became the active window) and
  # `process_gone` (a web view process crashed) from their callbacks. Only on one platform:
  # `on_zoom` / `zoom_requested` (macOS, AppKit's zoom goes to
  # `NativeWindow`), `show_maximized=` (Windows, `show` maximizes), calls
  # through shared buffers (Windows, `take_call`).
  class WebView
    class Error < Exception
    end

    Log = ::Log.for("webview")

    {% unless flag?(:windows) %}
      # WebKitGTK and WKWebView: the script message handler the page posts to
      private HANDLER = "radbas"
      private POST    = "(message) => window.webkit.messageHandlers.#{HANDLER}.postMessage(message)"
      # the page and its files are served from here, see `load`; registered
      # once per process (`EventLoop`)
      SCHEME = "radbas"
      private ORIGIN = "#{SCHEME}://app/"
    {% end %}

    # The start page of the embedded page, see `load`.
    INDEX = "index.html"

    # Calls with `fetch` go to `ORIGIN` + this + `<id>/<action>`, see `answer`.
    IPC_PATH = "__ipc/"

    # From this size on (JSON text), the embedded page calls with `fetch`.
    LARGE_CALL = 64 * 1024

    # `read_body` reads a request body in chunks of this size.
    private BODY_CHUNK = 64 * 1024

    # The page fetches a binary result of a posted call with this action,
    # the payload is the number it got in the reply.
    RESULT_ACTION = "__result"

    # What the page posts once it has loaded (`load`, then the fonts it uses),
    # see `show_when_ready`. Not JSON, so it's never taken for a call.
    READY = "__ready"

    # What the page posts first, each time it's loaded (a reload, a Vite
    # full reload): the calls of the page before are let go, see
    # `on_page_load`. Not JSON either.
    PAGE = "__page"

    # How the page makes a call through shared buffers (see `BRIDGE`):
    # `"__send <id> <binary 0|1> <size> <action>"`. With a body (*size* > 0)
    # it gets a buffer to put it in, and posts `"__filled <id>"` once it has.
    # Not JSON either.
    SHARED_SEND   = "__send"
    SHARED_FILLED = "__filled"

    # A call the page sends through shared buffers, see `SHARED_SEND`.
    record SharedSend, id : Int64, binary : Bool, size : Int64, action : String

    # The page has put the body of call *id* into its buffer.
    record SharedFilled, id : Int64

    # The page's side of the bridge (js/inject/bridge.js, linted and tested
    # with `@radbas/desktop`): a JS function that defines `__call`, `__reply`,
    # `__channel` and `__batch`, see `.bridge`.
    #
    # `__call(action, payload, { onMessage, signal })`. Each call has an id.
    # It is posted as `{ id, action, payload }` (bytes as base64 in `bytes`)
    # and answered with `__reply(id, result, kind)`; kind 3 rejects with the
    # handler's error, `{ error: true, message }`, which is a 500 on the
    # other ways. Bytes and JSON from
    # `LARGE_CALL` on go another way if the page has one
    # (`window.__radbasIpc`), then it also posts `raw` and a binary or large
    # result comes back as a number (kind 2) to get it with that way
    # (`RESULT_ACTION`), instead of in the reply (bytes as base64, kind 1):
    # - `fetch` from the embedded page: the payload is the request body, the
    #   result the response
    # - shared buffers (WebView2, where `fetch` takes ~100 ms per 10 MB):
    #   memory the page and Crystal both see. The page posts `SHARED_SEND`,
    #   gets a buffer for the body, fills it and posts `SHARED_FILLED`; the
    #   result comes in a buffer of its own, which the page keeps
    # Posting is faster for small calls, the others for large and binary ones
    # (numbers in DESIGN.md).
    #
    # `Call#emit` calls `__channel(id, data)`, which goes to `onMessage`.
    # Aborting `signal` rejects the call at once and posts `{ cancel: id }`
    # (`Call#cancelled?`), its result is ignored.
    #
    # Replies to posted calls come in the same batches as `__message` and
    # `__channel`; any other reply waits for the batch its `X-Radbas-Batch`
    # header names (see `Api`), so either way a handler's messages arrive
    # before its result.
    BRIDGE = {{ read_file("#{__DIR__}/../../js/inject/bridge.js") }}.rstrip.rchop(';')

    # A call the page made with `fetch` or through shared buffers, see
    # `on_request`. Answer it with `finish`, on the UI thread.
    class Request
      # the page's id for the call
      getter id : Int64
      getter action : String
      # JSON text, or the bytes as they were sent
      getter body : Body
      # the platform's handle, see `complete`
      protected getter native : Void*
      protected property? finished = false
      @cancelled = Atomic(Bool).new(false)

      def initialize(@id : Int64, @action : String, @body : Body, @native : Void*)
      end

      # True once the page gave up on it (the page is gone, or the call was
      # aborted). `finish` does nothing then. Safe from any thread.
      def cancelled? : Bool
        @cancelled.get
      end

      protected def cancel : Nil
        @cancelled.set(true)
      end
    end

    # the same on every platform, `MIME` would ask the system first
    MIME.register(".html", "text/html")
    MIME.register(".js", "application/javascript")
    MIME.register(".mjs", "application/javascript")
    MIME.register(".css", "text/css")

    # A response: HTTP status, MIME type (no parameters), body, and more
    # headers if there are any.
    record Resource, status : Int32, type : String, body : Bytes, headers : Hash(String, String)? = nil do
      def self.text(status : Int32, message : String) : Resource
        new(status, "text/plain", message.to_slice)
      end

      # The header fields every response carries, then `headers`:
      # `Content-Type` (`fetch` sees only these) and no caching (a new build
      # must not get the old files from the cache).
      def header_fields : Hash(String, String)
        fields = {"Content-Type" => type, "Cache-Control" => "no-store"}
        headers.try { |extra| fields.merge!(extra) }
        fields
      end

      # the status line's reason phrase
      def reason : String
        HTTP::Status.new(status).description || "Error"
      end
    end

    # A request body as one slice, read in chunks: the block fills the
    # buffer it gets and returns how much it put there, 0 at the end.
    protected def self.read_body(& : Bytes -> Int) : Bytes
      io = IO::Memory.new
      buffer = Bytes.new(BODY_CHUNK)
      loop do
        count = yield buffer
        break if count <= 0
        io.write(buffer[0, count])
      end
      io.to_slice
    end

    # Called instead of closing on the close button, Alt+F4 and Cmd+W. Closes
    # the window with `close`, or doesn't. Without it the window closes.
    property on_close_request : Proc(Nil)?

    # Called on the UI thread once the native window is gone, however it was
    # closed (`close`, or by the OS without an `on_close_request`). The view
    # does nothing any more after that.
    property on_closed : Proc(Nil)?

    # Called on the UI thread when the window becomes the active one.
    property on_focus : Proc(Nil)?

    # Called (on the UI thread, outside any web view callback) with what
    # happened when the web view can't go on: its browser process is gone,
    # or the page crashed again right after it was reloaded (see
    # `process_gone`). Without it, that is only logged and the window stays
    # empty.
    property on_crash : Proc(String, Nil)?

    # Called on the UI thread when a page starts (see `PAGE`), after the
    # calls of the page before that were made with `fetch` or through shared
    # buffers were let go: they won't be answered. `Api` cancels its calls.
    property on_page_load : Proc(Nil)?

    # A page that crashes within this long after the last reload isn't
    # reloaded again, see `process_gone`.
    private RELOAD_GUARD = 10.seconds

    # the views by the native objects their callbacks get, see `track`
    @@views = {} of Void* => WebView

    @on_message : Proc(String, Nil)?
    @on_request : Proc(Request, Nil)?
    # calls `answer` handed to `on_request`, by `Request#native`, until `finish`
    @requests = {} of Void* => Request
    @files = {} of String => Bytes
    # pages from here may post messages, nil until `load` / `load_url`
    @origin : String? = nil
    # see `process_gone`
    @last_reload : Time::Instant? = nil
    # `show_when_ready` waits for the page
    @show_pending = false
    @on_shown : Proc(Bool, Nil)?
    @closed = false

    # The script that defines `__call` for the page, see `BRIDGE`. *post*: a
    # JS function that sends a string to Crystal. *origin*: where the page
    # may `fetch` calls to, nil if it can't. *shared*: calls go through
    # shared buffers instead (WebView2).
    def self.bridge(post : String, origin : String?, shared : Bool = false) : String
      config = {
        origin: origin, shared: shared, ipcPath: IPC_PATH, largeCall: LARGE_CALL, resultAction: RESULT_ACTION,
        ready: READY, page: PAGE, sharedSend: SHARED_SEND, sharedFilled: SHARED_FILLED,
      }
      "(#{BRIDGE})(#{post}, #{config.to_json});"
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
      name = INDEX if name.empty?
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

    # *block* gets every call the page makes with `fetch`, on the UI thread,
    # inside the web view's callback: it must not raise or run a modal loop.
    # Answer each with `finish`. Set it before `load`.
    def on_request(&block : Request ->) : Nil
      @on_request = block
    end

    # Answers *request* with *resource*. UI thread only. Does nothing if it
    # is answered already or the page gave up on it.
    def finish(request : Request, resource : Resource) : Nil
      return if request.finished?
      request.finished = true
      @requests.delete(request.native)
      complete(request.native, resource) unless request.cancelled?
    rescue ex
      Log.error(exception: ex) { "can't answer '#{request.action}'" } rescue nil
    end

    # Shows *path* (`index.html`, may have a query or hash) from *files* (see
    # `Page`), served with the other files from the app's own origin
    # (`ORIGIN`).
    def load(files : Hash(String, Bytes), path : String = INDEX) : Nil
      @files = files
      open_page("#{ORIGIN}#{path.lchop('/')}")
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

    # Shows the window once the page has loaded (it posts `READY`), or after
    # *timeout* if it doesn't, e.g. the page can't be loaded. A hidden web
    # view doesn't paint, so this is as close to its first frame as it gets:
    # shown right after `load`, the window would show an empty page until the
    # page's scripts have run. *block* runs once the window is shown, with
    # whether the page was ready. Call it after `load`, on the UI thread.
    def show_when_ready(timeout : Time::Span, &block : Bool ->) : Nil
      @on_shown = block
      @show_pending = true
      # the UI thread is blocked inside C, plain `spawn` wouldn't run
      Fiber::ExecutionContext::Isolated.new("show") do
        sleep timeout
        dispatch { show_once(false) }
      end
    end

    # The first call shows the window, see `show_when_ready`. UI thread.
    private def show_once(ready : Bool) : Nil
      return if !@show_pending || @closed
      @show_pending = false
      show
      @on_shown.try &.call(ready)
    end

    # Runs *block* on the UI thread, soon, see `EventLoop#dispatch`. Safe to
    # call from any thread, nothing may raise out of *block* (it's logged).
    def dispatch(&block : ->) : Nil
      EventLoop.instance?.try &.dispatch(&block)
    end

    # The view whose native window, browser or other native object (as the
    # platform `track`ed it) is *native*, nil if none (any more). UI thread.
    def self.find(native : Void*) : WebView?
      @@views[native]?
    end

    # Platform code registers the native objects its callbacks get, so they
    # find the view with `find`. This also keeps the view alive until
    # `closed`, which callbacks with the view as their data rely on.
    protected def track(native : Void*) : Nil
      @@views[native] = self
    end

    # How many views are `track`ed, see `App#live_counts`.
    protected def self.tracked : Int32
      @@views.values.uniq!.size
    end

    # How many calls `take_call` handed on are still unanswered, see
    # `App#live_counts`.
    protected def pending_requests : Int32
      @requests.size
    end

    # Whether the window is gone, see `on_closed`.
    def closed? : Bool
      @closed
    end

    # Closes the window: the page is gone, `on_closed` is called. No question
    # asked (see `request_close`). Does nothing once it's closed. UI thread.
    def close : Nil
      return if @closed
      destroy_window
      # in case the platform didn't report it (yet)
      closed
    end

    # Like the window's close button: asks `on_close_request`, or closes.
    def request_close : Nil
      close if !@closed && close_requested
    end

    # Platform code calls it once the native window is gone (or going): lets
    # go of the page's calls and the native objects, then `on_closed`.
    # Nothing raises out of it.
    protected def closed : Nil
      return if @closed
      @closed = true
      @show_pending = false
      # `eval`, `receive` and `take_call` do nothing without an origin
      @origin = nil
      drop_requests
      @@views.reject! { |_, view| view.same?(self) }
      begin
        release
      rescue ex
        Log.error(exception: ex) { "can't release the web view" } rescue nil
      end
      @on_closed.try &.call
    rescue ex
      Log.error(exception: ex) { "close handler failed" } rescue nil
    end

    # Platform code calls it when the window became the active one.
    protected def focused : Nil
      @on_focus.try &.call unless @closed
    rescue ex
      Log.error(exception: ex) { "focus handler failed" } rescue nil
    end

    # Platform code calls it with what the page at *source* (its URL)
    # posted. Only the loaded page may talk to Crystal: anything the web view
    # navigates to can post too.
    protected def receive(message : String, source : String) : Nil
      unless trusted?(source)
        Log.warn { "ignoring a message from #{source}" }
        return
      end
      case message
      when READY
        show_once(true)
        return
      when PAGE
        drop_requests
        @on_page_load.try &.call
        return
      end
      @on_message.try &.call(message)
    rescue ex
      Log.error(exception: ex) { "message handler failed" } rescue nil
    end

    # Platform code calls it when a process of the web view is gone, with
    # what happened (for the log). *page*: only the page's (web content /
    # renderer) process, reloading the page brings it back; otherwise the
    # whole browser is gone. The page is reloaded once, a second crash right
    # after (`RELOAD_GUARD`) goes to `on_crash`, like a browser that's gone.
    protected def process_gone(page : Bool, detail : String) : Nil
      Log.error { detail }
      if page
        recent = @last_reload.try { |last| Time.instant - last < RELOAD_GUARD }
        @last_reload = Time.instant
        return reload unless recent
        detail = "#{detail}, again right after a reload"
      end
      # not from inside the web view's callback, `on_crash` shows a dialog
      dispatch { @on_crash.try &.call(detail) }
    rescue ex
      Log.error(exception: ex) { "can't handle a crash" } rescue nil
    end

    # Platform code calls it when the OS asks the window to close: true if it
    # may, otherwise `on_close_request` decides. Nothing raises out of it.
    protected def close_requested : Bool
      handler = @on_close_request || return true
      handler.call
      false
    rescue ex
      Log.error(exception: ex) { "close request failed, closing" } rescue nil
      true
    end

    # Whether *path* (percent-encoded, may start with `/`) is a call
    # (`IPC_PATH`), not a file.
    def self.ipc?(path : String) : Bool
      path.lchop('/').starts_with?(IPC_PATH)
    end

    # The id and action of a call to *path*, nil if it isn't
    # `IPC_PATH` + `<id>/<action>`.
    def self.ipc_call(path : String) : {Int64, String}?
      id, _, action = (path.lchop('/').lchop?(IPC_PATH) || return).partition('/')
      number = id.to_i64? || return
      {number, URI.decode(action)} unless action.empty?
    end

    # The shared buffer message in *message* (see `SHARED_SEND`), nil if it
    # isn't a well-formed one.
    def self.parse_shared(message : String) : (SharedSend | SharedFilled)?
      kind, _, rest = message.partition(' ')
      case kind
      when SHARED_SEND
        fields = rest.split(' ', 4)
        return unless fields.size == 4
        id, binary, size, action = fields
        number = id.to_i64? || return
        length = size.to_i64? || return
        SharedSend.new(number, binary == "1", length, action) if length >= 0 && !action.empty?
      when SHARED_FILLED
        rest.to_i64?.try { |number| SharedFilled.new(number) }
      end
    end

    # Platform code calls it for a request to `ORIGIN` with the URL's *path*
    # and the HTTP *method*. Files are answered right away. A call goes to
    # `on_request` and nil comes back: the platform keeps *native* (its
    # handle for the request) and answers it in `complete`, which always
    # comes later. The block gives the main frame's URL (frames are blocked
    # by the CSP, like for `receive`), the `Content-Type` header and the
    # body; it's only asked for calls. Nothing raises out of it.
    protected def answer(path : String, method : String, native : Void*, & : -> {String?, String?, Bytes}) : Resource?
      return serve(path) unless WebView.ipc?(path)
      id, action = WebView.ipc_call(path) || return Resource.text(400, "expected #{IPC_PATH}<id>/<action>")
      return Resource.text(405, "calls are POST requests") unless method == "POST"
      source, type, body = yield
      binary = type.try(&.partition(';')[0].strip) == "application/octet-stream"
      take_call(id, action, binary ? body : String.new(body), source, native)
    rescue ex
      Log.error(exception: ex) { "can't take a call to #{path}" } rescue nil
      Resource.text(500, "internal error")
    end

    # Hands call *id* from the page at *source* (its URL) to `on_request`,
    # like `answer`: nil, then the platform answers it in `complete` with
    # its handle *native*; or the response if it can't be taken.
    protected def take_call(id : Int64, action : String, body : Body, source : String?, native : Void*) : Resource?
      unless trusted?(source)
        Log.warn { "ignoring a call from #{source}" }
        return Resource.text(403, "not allowed from #{source}")
      end
      handler = @on_request || return Resource.text(503, "calls aren't handled")
      request = Request.new(id, action, body, native)
      @requests[native] = request
      handler.call(request)
      nil
    end

    # Whether the page at *source* (its URL) may talk to Crystal: only the
    # loaded page, anything the web view navigates to can post too.
    protected def trusted?(source : String?) : Bool
      origin = @origin
      !origin.nil? && !source.nil? && source.starts_with?(origin)
    end

    # Platform code calls it when the page gave up on the call with
    # *native* (it navigated away, or aborted the `fetch`). True if it wasn't
    # answered yet: `complete` won't be called for it any more.
    protected def stopped(native : Void*) : Bool
      request = @requests.delete(native) || return false
      request.cancel
      true
    end

    # Lets go of every call not answered yet: a new page started (`PAGE`),
    # or the window is `closed`.
    protected def drop_requests : Nil
      @requests.each do |native, request|
        request.cancel
        complete(native, nil) rescue nil
      end
      @requests.clear
    end

    # The file at *path*, see `WebView.resource`.
    private def serve(path : String) : Resource
      resource = WebView.resource(@files, path)
      Log.warn { String.new(resource.body) } if resource.status == 404
      resource
    rescue ex
      Log.error(exception: ex) { "can't serve #{path}" } rescue nil
      Resource.text(500, "internal error")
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
  {% raise "radbas-desktop: no web view for this platform" %}
{% end %}
