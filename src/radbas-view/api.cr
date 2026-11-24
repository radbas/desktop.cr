require "json"
require "./api_router"
require "./web_view"

module RadbasView
  # JS bridge: the page calls `__call(action, payload)` (see `WebView::BRIDGE`),
  # which posts `{id, action, payload}`; the result goes back once, via
  # `__reply(id, result)`, whenever the handler is done (see `HandlerMode`).
  # `publish` calls `__message(topic, data)`. Replies and messages are
  # collected in an `Outbox` and sent in order, one `eval` per loop iteration.
  class Api
    Log = ::Log.for("api")

    # A call the page posted.
    record Call, id : Int64, action : String, payload : JSON::Any

    # Scripts for the page, from any thread. They go out together, as one
    # `eval` (see `Api.batch_script`), in the order they were pushed.
    class Outbox
      @scripts = [] of String
      @closed = false
      @lock = Mutex.new

      # Adds *script* and yields, while still holding the lock, if it's the
      # first one since the last `take`: the caller schedules a `take` then.
      # Does nothing after `close`, and once `close` returned nobody is inside
      # the block any more.
      def push(script : String, &) : Nil
        @lock.synchronize do
          next if @closed
          @scripts << script
          yield if @scripts.size == 1
        end
      end

      # Everything pushed so far, in order; empty after `close`.
      def take : Array(String)
        @lock.synchronize do
          taken = @scripts
          @scripts = [] of String
          taken
        end
      end

      def close : Nil
        @lock.synchronize do
          @closed = true
          @scripts.clear
        end
      end

      def closed? : Bool
        @lock.synchronize { @closed }
      end
    end

    @router = ApiRouter.new
    # `view.run` blocks the main thread inside C, so async work needs its own threads
    @workers : Fiber::ExecutionContext::Parallel?
    @outbox = Outbox.new

    def initialize(@view : WebView)
      view.on_message { |message| receive(message) }
    end

    # The call in *message*, or why it's malformed (with the call id, if
    # there is one, to answer it).
    def self.parse(message : String) : Call | {Int64?, String}
      json = begin
        JSON.parse(message)
      rescue JSON::ParseException
        return {nil, "not JSON"}
      end
      fields = json.as_h? || return {nil, "not an object"}
      id = fields["id"]?.try(&.as_i64?) || return {nil, "no call id"}
      action = fields["action"]?.try(&.as_s?) || return {id, "expected __call(action: string, payload)"}
      Call.new(id, action, fields["payload"]? || JSON::Any.new(nil))
    end

    # The JS that settles call *id* with *result* (JSON as a JS literal).
    def self.reply_script(id : Int64, result : JSON::Any) : String
      "typeof __reply === 'function' && __reply(#{id}, #{result.to_json})"
    end

    # The JS that hands *payload* to the page's `__message`.
    def self.message_script(topic : String, payload) : String
      "typeof __message === 'function' && __message(#{topic.to_json}, #{payload.to_json})"
    end

    # *scripts* as one script. Each runs on its own: one that throws doesn't
    # stop the others, its error is rethrown afterwards (so it still reaches
    # `window.onerror`).
    def self.batch_script(scripts : Enumerable(String)) : String
      String.build do |io|
        scripts.each do |script|
          io << "try { " << script << "; } catch (e) { setTimeout(() => { throw e; }); }\n"
        end
      end
    end

    # Registers *handler* for `call(name, payload)` in the page, see `App#handle`.
    def handle(name : String, handler : ApiRouter::Handler, mode : HandlerMode = :sync) : Nil
      @router.register(name, handler, mode)
    end

    # :ditto:
    def handle(name : String, mode : HandlerMode = :sync, &block : JSON::Any -> JSON::Any) : Nil
      handle(name, block, mode)
    end

    # Calls `__message(topic, payload)` in the page, after the replies and
    # messages sent before. Safe to call from any thread. Does nothing after
    # `close`.
    def publish(topic : String, payload) : Nil
      send(Api.message_script(topic, payload))
    end

    # Stops talking to the view, call before it's destroyed. Async handlers
    # still running finish, but their results are dropped, and sync ones that
    # haven't started yet don't run.
    def close : Nil
      @outbox.close
    end

    # UI thread, inside the web view's callback: only parses and queues,
    # nothing may raise out of it
    private def receive(message : String) : Nil
      return if @outbox.closed?
      case call = Api.parse(message)
      in Call
        process(call)
      in Tuple
        id, reason = call
        Log.error { "malformed __call: #{reason}" }
        reply(id, @router.error(reason)) if id
      end
    rescue ex
      Log.error(exception: ex) { "__call failed" } rescue nil
    end

    private def process(call : Call) : Nil
      case @router.mode(call.action)
      in .sync?
        # outside the web view's callback: a handler may run a modal loop
        # (dialogs, moving the window), which isn't safe in there. Called on
        # the UI thread, like `close`, so the view still exists.
        @view.dispatch do
          next if @outbox.closed?
          reply(call.id, @router.call(call.action, call.payload))
          # already on the UI thread, no need to wait for the scheduled flush
          flush
        end
      in .async?
        workers.spawn { reply(call.id, @router.call(call.action, call.payload)) }
      end
    end

    private def workers : Fiber::ExecutionContext::Parallel
      @workers ||= Fiber::ExecutionContext::Parallel.new("api", 4)
    end

    # any thread
    private def reply(id : Int64, result : JSON::Any) : Nil
      send(Api.reply_script(id, result))
    end

    # any thread: queues *script*, the first one since the last flush
    # schedules one
    private def send(script : String) : Nil
      @outbox.push(script) { @view.dispatch { flush } }
    end

    # UI thread: everything queued so far, as one `eval`
    private def flush : Nil
      scripts = @outbox.take
      @view.eval(Api.batch_script(scripts)) unless scripts.empty?
    end
  end
end
