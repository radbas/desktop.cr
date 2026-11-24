require "log"
require "mime"
require "uri"

module RadbasView
  # The native window with the web view in it (WebKitGTK, WKWebView,
  # WebView2), created hidden: configure it (see `NativeWindow`), then `show`,
  # or `show_when_ready` after `load`.
  #
  # The page calls Crystal with `__call(action, payload)` (installed by
  # `BRIDGE` before any page script): it posts a string, which arrives in
  # the `on_message` block, and `eval` answers; or, from the embedded page,
  # with `fetch` to `ORIGIN` + `IPC_PATH` + id/action, which arrives in the
  # `on_request` block and is answered with `finish`.
  #
  # Layers: `platform/*` (C bindings) < `WebView` (window, browser, event
  # loop) < `NativeWindow` (window chrome, only through `window`) < `Api` and
  # the handlers < `App`.
  #
  # Platform files implement:
  #   initialize(title, debug, state_dir)  raises `Error`; *state_dir* is where
  #                       the web view may keep its profile (only WebView2 does);
  #                       adds `WebView.bridge` with `ORIGIN`, or nil if the
  #                       web view can't pass the bodies of calls to `answer`
  #   window              the native window (GtkWindow* / NSWindow* / HWND), for `NativeWindow`
  #   browser             the native web view (WebKitWebView* / WKWebView* / ICoreWebView2Controller*)
  #   ORIGIN              where `load` serves the page from, ends with `/`
  #   background=(rgb)    the web view's background until the page paints and around
  #                       its last frame while a resize renders
  #   disable_zoom        switch off the web view's own zoom (Ctrl + wheel, pinch)
  #   min_size=, size=, add_init_script, eval, show, run, terminate, destroy
  #   navigate(url)       private, open *url* in the web view
  #   wake                private, make the UI thread call `drain` soon, from any thread
  #   complete(native, resource)  private, answer a call `answer` or `take_call`
  #                       deferred, or with nil only let go of it (UI thread)
  # and call `drain`, `receive` (what the page posted), `answer` (a request
  # to `ORIGIN`), `stopped` (the page gave up on a call) and `close_requested`
  # (the OS asks the window to close) from their callbacks; `destroy` calls
  # `drop_requests` first. Only on one platform: `on_zoom` (macOS, AppKit's zoom),
  # `show_maximized=` (Windows, `show` maximizes), calls through shared
  # buffers (Windows, `take_call`).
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

    # Calls with `fetch` go to `ORIGIN` + this + `<id>/<action>`, see `answer`.
    IPC_PATH = "__ipc/"

    # From this size on (JSON text), the embedded page calls with `fetch`.
    LARGE_CALL = 64 * 1024

    # The page fetches a binary result of a posted call with this action,
    # the payload is the number it got in the reply.
    RESULT_ACTION = "__result"

    # What the page posts once it has loaded (`load`, then the fonts it uses),
    # see `show_when_ready`. Not JSON, so it's never taken for a call.
    READY = "__ready"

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

    # Defines `__call`, `__reply`, `__channel` and `__batch`. `%{post}` is a
    # JS function that sends a string to Crystal, `%{origin}` the app's
    # origin as a JS string, or `null` if calls can't use `fetch`.
    # `%{shared}`: whether calls go through shared buffers instead of
    # `fetch` (WebView2).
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
    BRIDGE = <<-JS
      (() => {
        const post = %{post};
        const origin = %{origin};
        const shared = %{shared};
        const ipc = origin !== null && location.href.startsWith(origin) ? `${origin}#{IPC_PATH}` : null;

        const isBytes = value => value instanceof ArrayBuffer || ArrayBuffer.isView(value);
        const asBytes = value => (ArrayBuffer.isView(value)
          ? new Uint8Array(value.buffer, value.byteOffset, value.byteLength)
          : new Uint8Array(value));
        const toBase64 = (bytes) => {
          let text = '';
          for (let i = 0; i < bytes.length; i += 0x8000) {
            text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
          }
          return btoa(text);
        };
        const fromBase64 = (text) => {
          const raw = atob(text);
          const bytes = new Uint8Array(raw.length);
          for (let i = 0; i < raw.length; i++) {
            bytes[i] = raw.charCodeAt(i);
          }
          return bytes.buffer;
        };

        let batch = 0;
        const waiting = new Set();
        window.__batch = (n) => {
          batch = n;
          for (const wait of waiting) {
            if (wait.n <= n) {
              waiting.delete(wait);
              wait.resolve();
            }
          }
        };
        const seen = n => (n <= batch ? null : new Promise(resolve => waiting.add({ n, resolve })));

        const pending = new Map();
        const channels = new Map();
        // a reply still on its way from before a reload can't settle a call
        // of the new page
        let next = Math.floor(Math.random() * 2 ** 40);

        // a handler's error is `{ error: true, message }` (JSON), anything
        // else that failed is text
        const settle = (status, result) => {
          if (status >= 400) {
            throw typeof result === 'string' ? new Error(result) : result;
          }
          return result;
        };

        const viaFetch = async (id, action, body, binary) => {
          const response = await fetch(`${ipc}${id}/${encodeURIComponent(action)}`, {
            method: 'POST',
            headers: { 'Content-Type': binary ? 'application/octet-stream' : 'application/json' },
            body,
          });
          const type = response.headers.get('Content-Type');
          const result = type === 'application/octet-stream'
            ? await response.arrayBuffer()
            : type === 'application/json' ? await response.json() : await response.text();
          await seen(Number(response.headers.get('X-Radbas-Batch')));
          return settle(response.status, result);
        };

        // shared buffers: the bodies waiting for their buffer and the calls
        // waiting for their result, by id
        const uploads = new Map();
        const results = new Map();
        if (shared) {
          chrome.webview.addEventListener('sharedbufferreceived', (event) => {
            const data = event.additionalData;
            const buffer = event.getBuffer();
            if (data.upload !== undefined) {
              const body = uploads.get(data.upload);
              if (body) {
                uploads.delete(data.upload);
                new Uint8Array(buffer).set(body);
                post(`#{SHARED_FILLED} ${data.upload}`);
              }
              chrome.webview.releaseBuffer(buffer);
              return;
            }
            const resolve = results.get(data.result);
            results.delete(data.result);
            if (resolve) {
              resolve({ buffer, data });
            }
            else {
              chrome.webview.releaseBuffer(buffer);
            }
          });
        }
        const decoder = new TextDecoder();
        const encoder = new TextEncoder();

        const viaShared = async (id, action, body, binary) => {
          const bytes = binary ? asBytes(body) : encoder.encode(body);
          if (bytes.length > 0) {
            uploads.set(id, bytes);
          }
          const received = new Promise(resolve => results.set(id, resolve));
          post(`#{SHARED_SEND} ${id} ${binary ? 1 : 0} ${bytes.length} ${action}`);
          const { buffer, data } = await received;
          let result;
          if (data.type !== 'application/octet-stream') {
            try {
              const text = decoder.decode(new Uint8Array(buffer, 0, data.size));
              result = data.type === 'application/json' ? JSON.parse(text) : text;
            }
            finally {
              chrome.webview.releaseBuffer(buffer);
            }
          }
          else if (data.size === 0) {
            // a buffer has at least one byte
            chrome.webview.releaseBuffer(buffer);
            result = new ArrayBuffer(0);
          }
          else {
            // the page keeps it
            result = buffer;
          }
          await seen(Number(data.headers?.['X-Radbas-Batch'] ?? 0));
          return settle(data.status, result);
        };

        // how bytes and large JSON go, null if they can't (they're posted)
        const exchange = shared ? viaShared : ipc !== null ? viaFetch : null;
        window.__radbasIpc = exchange !== null;

        // *fields*: the rest of the message, as JSON members
        const viaPost = (id, action, fields) => new Promise((resolve, reject) => {
          pending.set(id, { resolve, reject });
          post(`{"id":${id},"action":${JSON.stringify(action)},${fields}}`);
        });
        window.__reply = (id, result, kind) => {
          const call = pending.get(id);
          if (!call) {
            return;
          }
          pending.delete(id);
          if (kind === 1) {
            call.resolve(fromBase64(result));
          }
          else if (kind === 2) {
            exchange(++next, '#{RESULT_ACTION}', String(result), false).then(call.resolve, call.reject);
          }
          else if (kind === 3) {
            call.reject(result);
          }
          else {
            call.resolve(result);
          }
        };
        window.__channel = (id, data) => channels.get(id)?.(data);

        const send = async (id, action, payload) => {
          if (isBytes(payload)) {
            if (exchange !== null) {
              return exchange(id, action, payload, true);
            }
            return viaPost(id, action, `"bytes":"${toBase64(asBytes(payload))}"`);
          }
          const json = JSON.stringify(payload) ?? 'null';
          if (exchange !== null && json.length >= #{LARGE_CALL}) {
            return exchange(id, action, json, false);
          }
          return viaPost(id, action, `"payload":${json}${exchange !== null ? ',"raw":true' : ''}`);
        };

        window.__call = (action, payload, { onMessage, signal } = {}) => {
          if (signal?.aborted) {
            return Promise.reject(signal.reason);
          }
          const id = ++next;
          if (onMessage) {
            channels.set(id, onMessage);
          }
          let abort;
          const aborted = new Promise((_, reject) => {
            abort = () => {
              reject(signal.reason);
              post(`{"cancel":${id}}`);
            };
            signal?.addEventListener('abort', abort, { once: true });
          });
          return Promise.race([send(id, action, payload), aborted]).finally(() => {
            signal?.removeEventListener('abort', abort);
            channels.delete(id);
            pending.delete(id);
          });
        };

        // see `show_when_ready`: loaded, module scripts run, fonts in use loaded
        addEventListener('load', () => {
          (document.fonts?.ready ?? Promise.resolve()).then(() => post('#{READY}'));
        }, { once: true });
      })();
      JS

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

    # A response: HTTP status, MIME type (no parameters), body, and more
    # headers if there are any.
    record Resource, status : Int32, type : String, body : Bytes, headers : Hash(String, String)? = nil do
      def self.text(status : Int32, message : String) : Resource
        new(status, "text/plain", message.to_slice)
      end
    end

    # Called instead of closing on the close button, Alt+F4, Cmd+W, Cmd+Q and
    # Dock "Quit". Has to quit via `terminate`. Without it the window closes
    # and `run` ends.
    property on_close_request : Proc(Nil)?

    @queue = DispatchQueue.new
    @on_message : Proc(String, Nil)?
    @on_request : Proc(Request, Nil)?
    # calls `answer` handed to `on_request`, by `Request#native`, until `finish`
    @requests = {} of Void* => Request
    @files = {} of String => Bytes
    # pages from here may post messages, nil until `load` / `load_url`
    @origin : String? = nil
    # `show_when_ready` waits for the page
    @show_pending = false
    @on_shown : Proc(Bool, Nil)?

    # The script that defines `__call` for the page, see `BRIDGE`. *origin*:
    # where the page may `fetch` calls to, nil if it can't. *shared*: calls
    # go through shared buffers instead.
    def self.bridge(post : String, origin : String?, shared : Bool = false) : String
      BRIDGE % {post: post, origin: origin.to_json, shared: shared}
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
      return unless @show_pending
      @show_pending = false
      show
      @on_shown.try &.call(ready)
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
      unless trusted?(source)
        Log.warn { "ignoring a message from #{source}" }
        return
      end
      if message == READY
        show_once(true)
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

    # Platform code calls it in `destroy`: lets go of every call not
    # answered yet.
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
  {% raise "radbas-view: no web view for this platform" %}
{% end %}
