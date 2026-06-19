require "webview"
require "./app_api"
require "./api_handler"
require "./handler/*"

view_html = {{ read_file "./view/dist/index.html" }}

view = Webview.with_window(640, 480, Webview::SizeHints::MIN, "Controller") do |view|
  api = AppApi.new

  api.register_handler("fs/load_file", FileHandler.new({
    "app.js" => {{ read_file "./view/dist/app.js" }},
    "style.css" => {{ read_file "./view/dist/style.css" }},
  }))

  view.bind_typed("__remote", String, JSON::Any, &->api.process(String, JSON::Any))

  view.html = view_html
  view.run
end
