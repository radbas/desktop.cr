require "json"
require "../api"
require "../native_window"

module RadbasView
  # Window controls for a custom (web) title bar, `win` in `@radbas/view`.
  # Sync, `NativeWindow` only works on the UI thread.
  #
  # payload: "drag" | "minmax" | "minimize" | "maximize" | "restore" | "close"
  #        | "state" | "resize:<n|s|e|w|ne|nw|se|sw>"
  # result:  a `State` for "state", otherwise null
  class WindowHandler
    record State, frameless : Bool, maximized : Bool, platform : String do
      include JSON::Serializable
    end

    def initialize(@window : NativeWindow, @quit : Proc(Nil))
    end

    def register(api : Api) : Nil
      api.handle("window", String) { |action| call(action) }
    end

    def call(action : String) : State?
      case action
      when "drag"     then @window.drag
      when "minmax"   then @window.toggle_maximize
      when "minimize" then @window.minimize
      when "maximize" then @window.maximize
      when "restore"  then @window.restore
      when "close"    then @quit.call
      when "state"    then return State.new(@window.frameless?, @window.maximized?, NativeWindow::PLATFORM)
      when .starts_with?("resize:")
        edge = NativeWindow::Edge.parse?(action.lchop("resize:")) || raise ApiError.new("unknown edge in '#{action}'")
        @window.resize(edge)
      else
        raise ApiError.new("unknown window action '#{action}'")
      end
      nil
    end
  end
end
