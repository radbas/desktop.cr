require "./api_handler"
require "json"
require "webview"

class AppApi
  private alias Handler = ApiHandler | Proc(JSON::Any, JSON::Any)

  @handlers = {} of String => Handler

  def initialize(@view : Webview::Webview)
    # untyped bind so malformed calls from JS end up in our rescue instead of
    # raising inside webview's C callback
    view.bind("__call", Webview::JSProc.new { |args| process(args) })
  end

  def register_handler(name : String, handler : Handler)
    @handlers[name] = handler
  end

  # Safe to call from any thread.
  def publish(topic : String, payload)
    @view.dispatch do
      @view.eval("typeof __message === 'function' && __message(#{topic.to_json}, #{payload.to_json})")
    end
  end

  private def process(args : Array(JSON::Any)) : JSON::Any
    action = args[0]?.try(&.as_s?) || return error("expected __call(action: string, payload)")
    payload = args[1]? || JSON::Any.new(nil)

    if handler = @handlers[action]?
      return handler.call(payload)
    end
    error("handler for '#{action}' not found")
  rescue ex
    # GUI apps on Windows may have no usable stderr
    STDERR.puts "error in '#{action}': #{ex.inspect_with_backtrace}" rescue nil
    error(ex.message || ex.class.name)
  end

  private def error(message : String) : JSON::Any
    JSON::Any.new({
      "error"   => JSON::Any.new(true),
      "message" => JSON::Any.new(message),
    })
  end
end
