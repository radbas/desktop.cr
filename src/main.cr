require "webview"
require "./app_api"
require "./api_handler"
require "./app_info"
require "./app_log"
require "./native_window"
require "./handler/*"

# opt-in: hide the native title bar, the page draws its own
FRAMELESS = true
# window / web view background, keep in sync with the page background (view/src/global.css)
COLOR = {46_u8, 52_u8, 64_u8}
# dev tools only in non-release builds
DEBUG = {{ !flag?(:release) }}

LOG_FILE = AppLog.setup(AppDirs.state, DEBUG)
Log.info { "#{APP_NAME} #{APP_VERSION} starting" }

begin
  NativeWindow.app_id = APP_ID
  NativeWindow.webview_background = COLOR

  Webview.with_window(640, 480, Webview::SizeHints::MIN, APP_NAME, DEBUG) do |view|
    # MIN only sets a lower bound, on macOS the window starts at 0x0 without a real size
    view.size(800, 600, Webview::SizeHints::NONE)

    # call after any `view.size`, macOS resets the window style there
    window = NativeWindow.new(view)
    window.color = COLOR
    window.frameless! if FRAMELESS
    window.icon = {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice
    window.install_menu(APP_NAME)

    placement = AppDirs.state / "window"
    window.restore_placement(placement)

    # also for the close button, Alt+F4, Cmd+Q: the placement has to be
    # saved while the window still exists
    quitting = false
    quit = -> do
      # webview's teardown closes the window once more
      unless quitting
        quitting = true
        window.save_placement(placement)
        view.terminate
      end
    end
    window.on_close_request(&quit)

    api = AppApi.new(view)

    api.register_handler("fs/load_file", FileHandler.new({
      "app.js"    => {{ read_file "#{__DIR__}/../view/dist/app.js" }},
      "style.css" => {{ read_file "#{__DIR__}/../view/dist/style.css" }},
    }))

    # sync: runs on the UI thread, required for anything touching the window
    api.register_handler("window", WindowHandler.new(window, quit))
    api.register_handler("shell/open_url", ShellHandler.new(window))
    api.register_handler("log", LogHandler.new)

    # async: runs on a worker thread, the JS promise resolves when it's done
    # api.register_handler("slow", ->(payload : JSON::Any) { sleep 3.seconds; payload }, async: true)

    # `view.run` blocks the main thread inside C, so plain `spawn` does not run
    # while the window is open. Use an own execution context, `publish` is thread safe
    # (and a no-op once the app quits).
    # Fiber::ExecutionContext::Isolated.new("clock") do
    #   loop do
    #     sleep 1.second
    #     api.publish("time", Time.utc.to_s("%H:%M:%S"))
    #   end
    # end

    # lets the page keep its dev tools shortcuts, see view/src/main.ts
    view.init("window.__debug = #{DEBUG};")
    view.html = {{ read_file "#{__DIR__}/../view/dist/index.html" }}
    view.run
    api.close
  end
  Log.info { "quit" }
rescue ex
  Log.fatal(exception: ex) { "failed" } rescue nil
  message = ex.message || ex.class.name
  {% if flag?(:windows) %}
    # webview can't tell, it fails to create the window
    message += "\n\nIs the Microsoft Edge WebView2 Runtime installed?" if ex.is_a?(Webview::Error)
  {% end %}
  message += "\n\nLog: #{LOG_FILE}" if LOG_FILE
  NativeWindow.alert("#{APP_NAME} failed to start", message) rescue nil
  exit 1
end
