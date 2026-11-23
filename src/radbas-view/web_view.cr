require "log"

module RadbasView
  # The native window with the web view in it (WebKitGTK, WKWebView,
  # WebView2), created hidden: configure it (see `NativeWindow`), then `show`.
  #
  # The page talks to Crystal through one channel: `__call(action, payload)`
  # (installed by `BRIDGE` before any page script) posts a string, which
  # arrives in the `on_message` block; `eval` answers.
  #
  # Platform files implement `initialize(title, debug)`, the getters, `wake`
  # (make the UI thread call `drain` soon, from any thread) and everything
  # marked "platform" below.
  class WebView
    class Error < Exception
    end

    Log = ::Log.for("webview")

    # Defines `__call` / `__reply`. `%{post}` is a JS function that sends a
    # string to Crystal.
    BRIDGE = <<-JS
      (() => {
        const post = %{post};
        const pending = new Map();
        let next = 0;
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

    @queue = DispatchQueue.new
    @on_message : Proc(String, Nil)?

    # The script that defines `__call` for the page, see `BRIDGE`.
    def self.bridge(post : String) : String
      BRIDGE % {post: post}
    end

    # *block* gets every string the page posts, on the UI thread. Set it
    # before `html=`.
    def on_message(&block : String ->) : Nil
      @on_message = block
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

    # platform code calls it with what the page posted
    protected def receive(message : String) : Nil
      @on_message.try &.call(message)
    rescue ex
      Log.error(exception: ex) { "message handler failed" } rescue nil
    end
  end
end

{% if flag?(:linux) %}
  require "./web_view/gtk"
{% else %}
  # the platforms not ported yet still run on the webview shard
  require "./web_view/shard"
{% end %}
