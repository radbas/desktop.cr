require "json"
require "log"
require "../../bridge/api_router"

module Radbas::Desktop
  # :nodoc:
  #
  # Writes page errors and messages to the app log, `log` and
  # `forwardErrors` in `@radbas/desktop`. Messages from a window other than the
  # main one start with its label.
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

    def register(router : ApiRouter) : Nil
      router.register("log", Entry) { |entry, call| self.call(entry, call.window.label) }
    end

    # *label*: of the window it's from
    def call(entry : Entry, label : String = App::MAIN) : Nil
      message = entry.message
      message = "#{message[0, MAX_MESSAGE]}… (truncated)" if message.size > MAX_MESSAGE
      message = "[#{label}] #{message}" unless label == App::MAIN
      case entry.level
      when "debug" then Log.debug { message }
      when "info"  then Log.info { message }
      when "warn"  then Log.warn { message }
      else              Log.error { message }
      end
    end
  end
end
