require "json"
require "./api_router"
require "./web_view"

module RadbasView
  # JS bridge: the page calls `__call(action, payload)` (see `WebView::BRIDGE`),
  # which posts `{id, action, payload}`; the result goes back once, via
  # `__reply(id, result)`, whenever the handler is done (see `HandlerMode`).
  # `publish` calls `__message(topic, data)`.
  class Api
    Log = ::Log.for("api")

    # A call the page posted.
    record Call, id : Int64, action : String, payload : JSON::Any

    @router = ApiRouter.new
    # `view.run` blocks the main thread inside C, so async work needs its own threads
    @workers : Fiber::ExecutionContext::Parallel?
    # guards `@view` against workers once the web view is about to be destroyed
    @lock = Mutex.new
    @closed = false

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

    # The JS that settles call *id* with *result*.
    def self.reply_script(id : Int64, result : JSON::Any) : String
      "typeof __reply === 'function' && __reply(#{id}, #{result.to_json})"
    end

    # Registers *handler* for `call(name, payload)` in the page, see `App#handle`.
    def handle(name : String, handler : ApiRouter::Handler, mode : HandlerMode = :sync) : Nil
      @router.register(name, handler, mode)
    end

    # :ditto:
    def handle(name : String, mode : HandlerMode = :sync, &block : JSON::Any -> JSON::Any) : Nil
      handle(name, block, mode)
    end

    # Safe to call from any thread. Does nothing after `close`.
    def publish(topic : String, payload)
      dispatch { @view.eval("typeof __message === 'function' && __message(#{topic.to_json}, #{payload.to_json})") }
    end

    # Stops talking to the view, call before it's destroyed. Async handlers
    # still running finish, but their results are dropped, and sync ones that
    # haven't started yet don't run.
    def close : Nil
      @lock.synchronize { @closed = true }
    end

    # UI thread, inside the web view's callback: only parses and queues,
    # nothing may raise out of it
    private def receive(message : String) : Nil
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
        # (dialogs, moving the window), which isn't safe in there
        dispatch { reply(call.id, @router.call(call.action, call.payload)) }
      in .async?
        workers.spawn do
          result = @router.call(call.action, call.payload)
          dispatch { reply(call.id, result) }
        end
      end
    end

    private def workers : Fiber::ExecutionContext::Parallel
      @workers ||= Fiber::ExecutionContext::Parallel.new("api", 4)
    end

    # UI thread only
    private def reply(id : Int64, result : JSON::Any) : Nil
      @view.eval(Api.reply_script(id, result))
    end

    # runs *block* on the UI thread, unless closed by then
    private def dispatch(&block : ->) : Nil
      @lock.synchronize do
        next if @closed
        @view.dispatch do
          block.call unless @lock.synchronize { @closed }
        rescue ex
          Log.error(exception: ex) { "dispatched call failed" } rescue nil
        end
      end
    end
  end
end
