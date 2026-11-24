require "json"
require "log"
require "../api"

module RadbasView
  # Writes page errors and messages to the app log, `log` and
  # `forwardErrors` in `@radbas/view`.
  #
  # payload: `{ level?: "debug" | "info" | "warn" | "error", message: string }`
  class LogHandler
    Log = ::Log.for("view")

    # longer messages are cut, so the page can't fill the log in one call
    MAX_MESSAGE = 8_000

    struct Entry
      include JSON::Serializable

      # anything but debug, info and warn is an error
      getter level : String?
      getter message : String

      def initialize(@message : String, @level : String? = nil)
      end
    end

    def register(api : Api) : Nil
      api.handle("log", Entry) { |entry| call(entry) }
    end

    def call(entry : Entry) : Nil
      message = entry.message
      message = "#{message[0, MAX_MESSAGE]}… (truncated)" if message.size > MAX_MESSAGE
      case entry.level
      when "debug" then Log.debug { message }
      when "info"  then Log.info { message }
      when "warn"  then Log.warn { message }
      else              Log.error { message }
      end
    end
  end
end
