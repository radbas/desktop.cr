require "json"
require "log"
require "./api_error"
require "./handler_mode"
require "./call"

module Radbas::Desktop
  # :nodoc:
  #
  # What a call sends and a handler returns, on the wire: JSON text, or raw
  # bytes (an `ArrayBuffer` or typed array in the page).
  alias Body = String | Bytes

  # :nodoc:
  #
  # Maps action names to handlers and turns every failure into
  # `{ error: true, message }`. Knows nothing about the web view.
  class ApiRouter
    # A handler's answer: its result, or `{ error: true, message }`
    # (*error* set).
    record Reply, body : Body, error : Bool = false

    Log = ::Log.for("api")

    private record Route, run : Proc(Body, Call, Body), mode : HandlerMode

    @routes = {} of String => Route

    # Registers *block*, which gets the payload as a *type*, parsed straight
    # from the JSON with `type.from_json` (`JSON::Any` for any JSON, `Bytes`:
    # the raw bytes, as they were sent), and the `Call` if it takes a second
    # parameter. What it returns goes back with `to_json` (`Bytes`: as they
    # are, an `ArrayBuffer` in the page). A payload that isn't a *type* is
    # answered with an error before it runs. Raises `ArgumentError` if *name*
    # has a handler already.
    def register(name : String, type : T.class, mode : HandlerMode = :sync, &block : T, Call -> U) : Nil forall T, U
      run = ->(body : Body, call : Call) : Body do
        argument =
          {% if T == Bytes %}
            body.as?(Bytes) || raise ApiError.new("'#{name}' expects bytes, not JSON")
          {% else %}
            begin
              T.from_json(body.as?(String) || raise ApiError.new("'#{name}' expects JSON, not bytes"))
            rescue ex : JSON::ParseException | JSON::SerializableError | TypeCastError
              raise ApiError.new("invalid payload for '#{name}': #{ex.message}")
            end
          {% end %}
        # `U?`: a block that only raises is `NoReturn`, and Crystal would
        # compile this proc to "can't execute" instead of running it
        result = block.call(argument, call).as(U?)
        result.is_a?(Bytes) ? result : result.to_json
      end
      raise ArgumentError.new("a handler for '#{name}' is registered already") if @routes.has_key?(name)
      @routes[name] = Route.new(run, mode)
    end

    # sync for unknown actions, `call` answers them with an error right away
    def mode(action : String) : HandlerMode
      @routes[action]?.try(&.mode) || HandlerMode::Sync
    end

    # Runs the handler of *action* for *call*.
    def call(action : String, body : Body, call : Call = Call.new(0)) : Reply
      route = @routes[action]? || return error("handler for '#{action}' not found")
      Reply.new(route.run.call(body, call))
    rescue ex : ApiError
      error(ex.message || "error in '#{action}'")
    rescue ex
      Log.error(exception: ex) { "error in '#{action}'" } rescue nil
      error(ex.message || ex.class.name)
    end

    def error(message : String) : Reply
      Reply.new({error: true, message: message}.to_json, error: true)
    end
  end
end
