require "./api_handler"
require "json"

class AppApi
  private alias Handler = ApiHandler | Proc(JSON::Any, JSON::Any)

  @handlers = {} of String => Handler

  def register_handler(name : String, handler : Handler)
    @handlers[name] = handler
  end

  def process(action : String, payload : JSON::Any) : JSON::Any
    if handler = @handlers[action]?
      return handler.call(payload)
    end
    JSON::Any.new({
      "error" => JSON::Any.new(true),
      "message" => JSON::Any.new("handler for '#{action}' not found"),
    })
  end
end
