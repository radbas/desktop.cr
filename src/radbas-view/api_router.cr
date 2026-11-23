require "json"
require "log"
require "./api_handler"

module RadbasView
  # Maps action names to handlers and turns every failure into
  # `{ error: true, message }`. Knows nothing about the web view.
  class ApiRouter
    alias Handler = ApiHandler | Proc(JSON::Any, JSON::Any)

    Log = ::Log.for("api")

    private record Route, handler : Handler, mode : HandlerMode

    @routes = {} of String => Route

    def register(name : String, handler : Handler, mode : HandlerMode = :sync)
      @routes[name] = Route.new(handler, mode)
    end

    # sync for unknown actions, `call` answers them with an error right away
    def mode(action : String) : HandlerMode
      @routes[action]?.try(&.mode) || HandlerMode::Sync
    end

    def call(action : String, payload : JSON::Any) : JSON::Any
      route = @routes[action]? || return error("handler for '#{action}' not found")
      route.handler.call(payload)
    rescue ex : ApiError
      error(ex.message || "error in '#{action}'")
    rescue ex
      Log.error(exception: ex) { "error in '#{action}'" } rescue nil
      error(ex.message || ex.class.name)
    end

    def error(message : String) : JSON::Any
      JSON::Any.new({
        "error"   => JSON::Any.new(true),
        "message" => JSON::Any.new(message),
      })
    end
  end
end
