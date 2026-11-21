require "json"
require "../api_handler"
require "../native_window"

module RadbasView
  # Window controls for a custom (web) title bar.
  # Must be registered sync, `NativeWindow` only works on the UI thread.
  #
  # payload: "drag" | "minmax" | "minimize" | "maximize" | "restore" | "close"
  #        | "state" | "resize:<n|s|e|w|ne|nw|se|sw>"
  class WindowHandler
    include ApiHandler

    def initialize(@window : NativeWindow, @quit : Proc(Nil))
    end

    def call(payload : JSON::Any) : JSON::Any
      action = payload.as_s? || raise ApiError.new("expected a string action")

      case action
      when "drag"     then @window.drag
      when "minmax"   then @window.toggle_maximize
      when "minimize" then @window.minimize
      when "maximize" then @window.maximize
      when "restore"  then @window.restore
      when "close"    then @quit.call
      when "state"    then return state
      when .starts_with?("resize:")
        edge = NativeWindow::Edge.parse?(action.lchop("resize:")) || raise ApiError.new("unknown edge in '#{action}'")
        @window.resize(edge)
      else
        raise ApiError.new("unknown window action '#{action}'")
      end

      JSON::Any.new(nil)
    end

    private def state : JSON::Any
      JSON::Any.new({
        "frameless" => JSON::Any.new(@window.frameless?),
        "maximized" => JSON::Any.new(@window.maximized?),
        "platform"  => JSON::Any.new(NativeWindow::PLATFORM),
      })
    end
  end
end
