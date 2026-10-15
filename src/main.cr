require "webview"
require "./app_api"
require "./api_handler"
require "./native_window"
require "./handler/*"

# opt-in: hide the native title bar, the page draws its own
FRAMELESS = true
# window / title bar color, matches the page background
COLOR = {46_u8, 52_u8, 64_u8}
# dev tools only in non-release builds
DEBUG = {{ !flag?(:release) }}

Webview.with_window(640, 480, Webview::SizeHints::MIN, "Controller", DEBUG) do |view|
  # call after any `view.size`, macOS resets the window style there
  window = NativeWindow.new(view)
  window.color = COLOR
  window.frameless! if FRAMELESS

  api = AppApi.new(view)

  api.register_handler("fs/load_file", FileHandler.new({
    "app.js"    => {{ read_file "./view/dist/app.js" }},
    "style.css" => {{ read_file "./view/dist/style.css" }},
  }))

  # sync: runs on the UI thread, required for anything touching the window
  api.register_handler("window", WindowHandler.new(view, window))
  api.register_handler("shell/open_url", ShellHandler.new(window))

  # async: runs on a worker thread, the JS promise resolves when it's done
  # api.register_handler("slow", ->(payload : JSON::Any) { sleep 3.seconds; payload }, async: true)

  # `view.run` blocks the main thread inside C, so plain `spawn` does not run
  # while the window is open. Use an own execution context, `publish` is thread safe.
  # Fiber::ExecutionContext::Isolated.new("clock") do
  #   loop do
  #     sleep 1.second
  #     api.publish("time", Time.utc.to_s("%H:%M:%S"))
  #   end
  # end

  view.html = {{ read_file "./view/dist/index.html" }}
  view.run
end
