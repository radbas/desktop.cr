require "json"
require "webview"
require "./api_router"

# JS bridge: `__call(action, payload, id?)` and `__message(topic, data)`.
#
# Handlers run on the UI thread unless registered with `async: true`, then
# they run on a worker thread and the result is sent back via `__settle(id, result)`.
# Async handlers must not touch the view or `NativeWindow`, use `publish` instead.
class AppApi
  PENDING = JSON::Any.new({"__pending" => JSON::Any.new(true)})

  @router = ApiRouter.new
  # `view.run` blocks the main thread inside C, so async work needs its own threads
  @workers : Fiber::ExecutionContext::Parallel?

  def initialize(@view : Webview::Webview)
    # untyped bind so malformed calls from JS end up in our error instead of
    # raising inside webview's C callback
    view.bind("__call", Webview::JSProc.new { |args| process(args) })
  end

  def register_handler(name : String, handler : ApiRouter::Handler, async : Bool = false)
    @router.register(name, handler, async)
  end

  # Safe to call from any thread.
  def publish(topic : String, payload)
    eval_later("typeof __message === 'function' && __message(#{topic.to_json}, #{payload.to_json})")
  end

  private def process(args : Array(JSON::Any)) : JSON::Any
    action = args[0]?.try(&.as_s?) || return @router.error("expected __call(action: string, payload, id?)")
    payload = args[1]? || JSON::Any.new(nil)
    return @router.call(action, payload) unless @router.async?(action)

    id = args[2]?.try(&.as_i64?) || return @router.error("async handler '#{action}' needs a call id")
    workers.spawn do
      result = @router.call(action, payload)
      eval_later("typeof __settle === 'function' && __settle(#{id}, #{result.to_json})")
    end
    PENDING
  end

  private def workers : Fiber::ExecutionContext::Parallel
    @workers ||= Fiber::ExecutionContext::Parallel.new("api", 4)
  end

  private def eval_later(js : String)
    @view.dispatch { @view.eval(js) }
  end
end
