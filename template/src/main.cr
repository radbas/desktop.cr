require "radbas-desktop"
# plugins: native file dialogs (`dialog` in the page) and opening links in the browser
require "radbas-desktop/plugins/dialog"
require "radbas-desktop/plugins/shell"

# window / web view background, keep in sync with the page background (view/src/theme.css)
COLOR = {46_u8, 52_u8, 64_u8}

# what the Notes sample opens and lists
NOTE_EXTENSIONS = {".txt", ".md", ".markdown"}
MAX_NOTE_SIZE   = 2 * 1024 * 1024

app = Radbas::Desktop::App.new(
  Radbas::Desktop.app_info("../radbas-desktop.env"),
  # build the page first (`pnpm build` in view/), `bin/radbas-desktop build` does
  Radbas::Desktop.embed_page("../view/dist"),
  size: {1100, 720},
  min_size: {640, 480},
  # the page draws its own title bar (the Titlebar component)
  frameless: true,
  color: COLOR,
  icon: {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice,
  # Alt+F4, Cmd+Q, ... ask the page first: it asks about unsaved changes
  # (`onCloseRequest` in view/src/main.ts)
  confirm_close: true,
)
app.use(Radbas::Desktop::Dialog::Handler.new)
app.use(Radbas::Desktop::Shell::Handler.new)

# Handlers for `call(name, payload)` in the page (see view/src/lib/fs.ts). The
# payload is parsed into the given type, the result goes back as JSON. Sync
# handlers run on the UI thread, async ones on a worker thread (they must not
# touch the window). File IO can take a while, so these are async. An
# `ApiError` message reaches the page as is, other exceptions are logged as well.

record NoteFile, path : String, name : String, text : String do
  include JSON::Serializable
end

record WriteRequest, path : String, text : String do
  include JSON::Serializable
end

record DirEntry, name : String, path : String do
  include JSON::Serializable
end

app.handle("fs/read", String, mode: :async) do |path|
  size = File.size(path)
  if size > MAX_NOTE_SIZE
    raise Radbas::Desktop::ApiError.new("#{File.basename(path)} is too large (#{size.humanize_bytes})")
  end
  text = File.read(path)
  raise Radbas::Desktop::ApiError.new("#{File.basename(path)} is not a UTF-8 text file") unless text.valid_encoding?
  NoteFile.new(path, File.basename(path), text)
end

app.handle("fs/write", WriteRequest, mode: :async) do |request|
  File.write(request.path, request.text)
  nil
end

# the notes in a directory, sorted by name
app.handle("fs/list", String, mode: :async) do |dir|
  names = Dir.children(dir).select do |name|
    NOTE_EXTENSIONS.includes?(File.extname(name).downcase) && File.file?(File.join(dir, name))
  end
  names.sort_by(&.downcase).map { |name| DirEntry.new(name, File.join(dir, name)) }
end

# Background work needs its own execution context, `publish` is thread safe:
# app.on_start do
#   Fiber::ExecutionContext::Isolated.new("clock") do
#     loop do
#       sleep 1.second
#       app.publish("time", Time.utc.to_s("%H:%M:%S")) # onTopic('time', ...) in every window
#     end
#   end
# end

app.run
