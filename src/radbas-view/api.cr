require "json"
require "webview"
require "./api_router"

module RadbasView
  # JS bridge: `__call(action, payload, id?)` and `__message(topic, data)`.
  #
  # Sync handlers answer `__call` directly. Async and deferred ones (see
  # `HandlerMode`) answer `{ __pending: true }`, and the result follows via
  # `__settle(id, result)`.
  class Api
    PENDING = JSON::Any.new({"__pending" => JSON::Any.new(true)})

    Log = ::Log.for("api")

    @router = ApiRouter.new
    # `view.run` blocks the main thread inside C, so async work needs its own threads
    @workers : Fiber::ExecutionContext::Parallel?
    # guards `@view` against workers once the webview is about to be destroyed
    @lock = Mutex.new
    @closed = false

    def initialize(@view : Webview::Webview)
      # untyped bind so malformed calls from JS end up in our error instead of
      # raising inside webview's C callback
      view.bind("__call", Webview::JSProc.new { |args| process(args) })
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
      eval_later("typeof __message === 'function' && __message(#{topic.to_json}, #{payload.to_json})")
    end

    # Stops talking to the view, call before it's destroyed. Async handlers
    # still running finish, but their results are dropped, and deferred ones
    # that haven't started yet don't run.
    def close : Nil
      @lock.synchronize { @closed = true }
    end

    # runs inside webview's C callback, nothing may raise out of it
    private def process(args : Array(JSON::Any)) : JSON::Any
      action = args[0]?.try(&.as_s?) || return @router.error("expected __call(action: string, payload, id?)")
      payload = args[1]? || JSON::Any.new(nil)
      case @router.mode(action)
      in .sync?
        @router.call(action, payload)
      in .async?
        pending(action, args) { |id| workers.spawn { settle(id, @router.call(action, payload)) } }
      in .deferred?
        # next loop iteration on the UI thread, outside this callback
        pending(action, args) { |id| dispatch { settle(id, @router.call(action, payload)) } }
      end
    rescue ex
      Log.error(exception: ex) { "__call failed" } rescue nil
      @router.error(ex.message || ex.class.name)
    end

    private def workers : Fiber::ExecutionContext::Parallel
      @workers ||= Fiber::ExecutionContext::Parallel.new("api", 4)
    end

    # yields the call id, the result follows via `settle`
    private def pending(action : String, args : Array(JSON::Any), &) : JSON::Any
      id = args[2]?.try(&.as_i64?) || return @router.error("handler '#{action}' needs a call id")
      yield id
      PENDING
    end

    private def settle(id : Int64, result : JSON::Any)
      eval_later("typeof __settle === 'function' && __settle(#{id}, #{result.to_json})")
    end

    private def eval_later(js : String)
      dispatch { @view.eval(js) rescue nil }
    end

    # runs *block* on the UI thread, nothing may raise out of it
    private def dispatch(&block : ->) : Nil
      @lock.synchronize do
        next if @closed
        @view.dispatch do
          block.call
        rescue ex
          Log.error(exception: ex) { "dispatched call failed" } rescue nil
        end
      end
    end
  end
end
