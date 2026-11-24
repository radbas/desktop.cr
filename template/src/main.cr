require "radbas-view"

# window / web view background, keep in sync with the page background (view/src/theme.css)
COLOR = {46_u8, 52_u8, 64_u8}

# what the Notes sample opens and lists
NOTE_EXTENSIONS = {".txt", ".md", ".markdown"}
MAX_NOTE_SIZE   = 2 * 1024 * 1024

app = RadbasView::App.new(
  RadbasView.app_info("../radbas-view.env"),
  # build the page first (`pnpm build` in view/), `bin/radbas-view build` does
  RadbasView.embed_page("../view/dist"),
  size: {1100, 720},
  min_size: {640, 480},
  # the page draws its own title bar (the Titlebar component)
  frameless: true,
  color: COLOR,
  icon: {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice,
)

# Handlers for `call(name, payload)` in the page (see view/src/lib/fs.ts). Sync
# ones run on the UI thread, async ones on a worker thread (they must not touch
# the window). File IO can take a while, so these are async. An `ApiError`
# message reaches the page as is, other exceptions are logged as well.

# path -> { path, name, text }
app.handle("fs/read", mode: :async) do |payload|
  path = payload.as_s? || raise RadbasView::ApiError.new("expected a path")
  size = File.size(path)
  raise RadbasView::ApiError.new("#{File.basename(path)} is too large (#{size.humanize_bytes})") if size > MAX_NOTE_SIZE
  text = File.read(path)
  raise RadbasView::ApiError.new("#{File.basename(path)} is not a UTF-8 text file") unless text.valid_encoding?

  JSON::Any.new({
    "path" => JSON::Any.new(path),
    "name" => JSON::Any.new(File.basename(path)),
    "text" => JSON::Any.new(text),
  })
end

# { path, text } -> null
app.handle("fs/write", mode: :async) do |payload|
  hash = payload.as_h? || raise RadbasView::ApiError.new("expected { path, text }")
  path = hash["path"]?.try(&.as_s?) || raise RadbasView::ApiError.new("expected a path")
  text = hash["text"]?.try(&.as_s?) || raise RadbasView::ApiError.new("expected a text")
  File.write(path, text)
  JSON::Any.new(nil)
end

# directory -> [{ name, path }] of the notes in it
app.handle("fs/list", mode: :async) do |payload|
  dir = payload.as_s? || raise RadbasView::ApiError.new("expected a directory")
  names = Dir.children(dir).select do |name|
    NOTE_EXTENSIONS.includes?(File.extname(name).downcase) && File.file?(File.join(dir, name))
  end
  JSON::Any.new(names.sort_by(&.downcase).map do |name|
    JSON::Any.new({
      "name" => JSON::Any.new(name),
      "path" => JSON::Any.new(File.join(dir, name)),
    })
  end)
end

# Background work needs its own execution context, `publish` is thread safe:
# app.on_start do |api|
#   Fiber::ExecutionContext::Isolated.new("clock") do
#     loop do
#       sleep 1.second
#       api.publish("time", Time.utc.to_s("%H:%M:%S")) # onTopic('time', ...) in the page
#     end
#   end
# end

app.run
