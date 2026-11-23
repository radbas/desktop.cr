require "radbas-view"

# window / web view background, keep in sync with the page background (view/src/global.css)
COLOR = {46_u8, 52_u8, 64_u8}

app = RadbasView::App.new(
  RadbasView.app_info("../radbas-view.env"),
  # build the page first (`pnpm build` in view/), `bin/radbas-view build` does
  RadbasView.embed_page("../view/dist"),
  size: {800, 600},
  min_size: {640, 480},
  # the page draws its own title bar (the Titlebar component)
  frameless: true,
  color: COLOR,
  icon: {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice,
)

# Handlers for `call(name, payload)` in the page. Sync ones run on the UI
# thread, async ones on a worker thread (they must not touch the window).
app.handle("greet") { |payload| JSON::Any.new("hello #{payload.as_s? || "you"}") }
# app.handle("slow", mode: :async) { |payload| sleep 3.seconds; payload }

# Background work needs its own execution context, `publish` is thread safe:
# app.on_start do |api|
#   Fiber::ExecutionContext::Isolated.new("clock") do
#     loop do
#       sleep 1.second
#       api.publish("time", Time.utc.to_s("%H:%M:%S")) # topic$('time') in the page
#     end
#   end
# end

app.run
