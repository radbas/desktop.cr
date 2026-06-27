require "./api_handler"
require "json"
require "webview"

class AppApi
  private alias Handler = ApiHandler | Proc(JSON::Any, JSON::Any)

  @handlers = {} of String => Handler

  def initialize(@view : Webview::Webview)
    view.bind_typed("__call", String, JSON::Any, &->process(String, JSON::Any))
  end

  def register_handler(name : String, handler : Handler)
    @handlers[name] = handler
  end

  def publish(topic : String, payload)
    @view.dispatch do
      @view.eval("__message(#{topic.to_json}, #{payload.to_json})")
    end
  end

  private def process(action : String, payload : JSON::Any) : JSON::Any
    if handler = @handlers[action]?
      return handler.call(payload)
    end
    JSON::Any.new({
      "error"   => JSON::Any.new(true),
      "message" => JSON::Any.new("handler for '#{action}' not found"),
    })
  end
end
