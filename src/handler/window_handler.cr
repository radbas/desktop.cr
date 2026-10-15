require "json"
require "webview"
require "../api_handler"
require "../native_window"

# Window controls for a custom (web) title bar.
#
# payload: "drag" | "minmax" | "minimize" | "maximize" | "restore" | "close"
#        | "state" | "resize:<n|s|e|w|ne|nw|se|sw>"
class WindowHandler
  include ApiHandler

  def initialize(@view : Webview::Webview, @window : NativeWindow)
  end

  def call(payload : JSON::Any) : JSON::Any
    action = payload.as_s? || return error("expected a string action")

    case action
    when "drag"     then @window.drag
    when "minmax"   then @window.toggle_maximize
    when "minimize" then @window.minimize
    when "maximize" then @window.maximize
    when "restore"  then @window.restore
    when "close"    then @view.terminate
    when "state"    then return state
    when .starts_with?("resize:")
      edge = NativeWindow::Edge.parse?(action.lchop("resize:")) || return error("unknown edge in '#{action}'")
      @window.resize(edge)
    else
      return error("unknown window action '#{action}'")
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

  private def error(message : String) : JSON::Any
    JSON::Any.new({
      "error"   => JSON::Any.new(true),
      "message" => JSON::Any.new(message),
    })
  end
end
