require "json"
require "log"
require "../api_handler"

module RadbasView
  # Writes page errors and messages to the app log, see `forwardErrors` in
  # `@radbas/view` (js/src/window.ts).
  #
  # payload: `{ level: "debug" | "info" | "warn" | "error", message: string }`
  class LogHandler
    include ApiHandler

    Log = ::Log.for("view")

    # longer messages are cut, so the page can't fill the log in one call
    MAX_MESSAGE = 8_000

    def call(payload : JSON::Any) : JSON::Any
      entry = payload.as_h?
      message = entry.try(&.["message"]?).try(&.as_s?) || raise ApiError.new("expected { level, message }")
      message = "#{message[0, MAX_MESSAGE]}… (truncated)" if message.size > MAX_MESSAGE

      case entry.try(&.["level"]?).try(&.as_s?)
      when "debug" then Log.debug { message }
      when "info"  then Log.info { message }
      when "warn"  then Log.warn { message }
      else              Log.error { message }
      end

      JSON::Any.new(nil)
    end
  end
end
