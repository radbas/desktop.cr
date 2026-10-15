require "json"
require "./api_handler"

# Maps action names to handlers and turns every failure into
# `{ error: true, message }`. Knows nothing about the webview.
class ApiRouter
  alias Handler = ApiHandler | Proc(JSON::Any, JSON::Any)

  private record Route, handler : Handler, async : Bool

  @routes = {} of String => Route

  def initialize(@log : IO = STDERR)
  end

  def register(name : String, handler : Handler, async : Bool = false)
    @routes[name] = Route.new(handler, async)
  end

  def async?(action : String) : Bool
    @routes[action]?.try(&.async) || false
  end

  def call(action : String, payload : JSON::Any) : JSON::Any
    route = @routes[action]? || return error("handler for '#{action}' not found")
    route.handler.call(payload)
  rescue ex : ApiError
    error(ex.message || "error in '#{action}'")
  rescue ex
    # GUI apps on Windows may have no usable stderr
    @log.puts "error in '#{action}': #{ex.inspect_with_backtrace}" rescue nil
    error(ex.message || ex.class.name)
  end

  def error(message : String) : JSON::Any
    JSON::Any.new({
      "error"   => JSON::Any.new(true),
      "message" => JSON::Any.new(message),
    })
  end
end
