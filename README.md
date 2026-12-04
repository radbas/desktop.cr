# radbas View

Desktop apps with a web page as UI and Crystal behind it, in the platform's own web view: WebKitGTK on Linux,
WebView2 on Windows, WKWebView on macOS. No C or C++ library in between, the shard talks to them directly. Needs
Crystal >= 1.22.

System requirements of a built app:

- Linux: GTK 3 and WebKitGTK 4.1 (`webkit2gtk-4.1`) 2.40 or later
- macOS: macOS 11 or later (WKWebView is part of the system)
- Windows: Windows 10 1703 or later and the Microsoft Edge WebView2 Runtime (preinstalled on Windows 11)

This repo has three parts:

| Path        | What                                                                                                   |
| ----------- | ------------------------------------------------------------------------------------------------------ |
| `/`         | the `radbas-view` shard: windows, JS bridge, built-in handlers, plugins, build script (`bin/radbas-view`) |
| `js/`       | the `@radbas/view` npm package: `call()`, windows, error forwarding, dev bridge, Vite plugin          |
| `template/` | the starter app (Mithril page with its own title bar), copy it to start a new app                      |

An app only contains its own code: `src/main.cr`, its handlers, the page in `view/` and `radbas-view.env`. Updating
the framework means bumping the shard and the npm package, which always share the same version.

## Create an app

1. Copy `template/` somewhere (`git archive HEAD template | tar x --strip-components=1 -C my-app`).
2. In `shard.yml`, replace `path: ..` with `git: https://github.com/radbas/desktop.cr.git` and `version: ~> 0.1.0`.
   In `view/package.json`, replace `"@radbas/view": "workspace:^"` with `"^0.1.0"`.
3. Set name, id and bundle id in `radbas-view.env` and the name in `shard.yml`. Replace the icons in `src/assets/`.
4. `shards install` (this also puts the build script in `bin/`), then `bin/radbas-view build`.

Commit `shard.lock` and `view/pnpm-lock.yaml`. See `template/README.md` for working on the app.

## Crystal API

```crystal
require "radbas-view"

app = RadbasView::App.new(
  RadbasView.app_info("../radbas-view.env"),   # name, id, bundle id; version from shard.yml
  RadbasView.embed_page("../view/dist"),       # every file of the built page, at compile time
  size: {800, 600}, min_size: {640, 480},
  frameless: true,                             # the page draws its own title bar
  color: {46_u8, 52_u8, 64_u8},                # window background, match the page
  icon: {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice,
)

app.handle("greet", String) { |name| "hello #{name}" }      # sync, payload parsed as a String
app.handle("thumbnail", Bytes, mode: :async) { |png| ... }  # async, raw bytes in (and out)
app.handle("inspect", JSON::Any) { |payload| ... }          # any JSON
app.handle("where", Nil) { |_, call| call.window.label }    # the window that called
app.on_start { |window| ... }  # UI thread, once the main window exists
app.run                        # blocks until the app quits
```

The paths given to `app_info` and `embed_page` are relative to the calling file. Both read their files at compile
time, so build the page before the app. `app_info` checks the file and fails the compile with a message if a key is
missing or unknown, or the id isn't usable as a file name. The file has one `KEY=value` per line (`NAME`, `ID`,
`BUNDLE_ID`): no quotes, no spaces around `=`, everything after the first `=` is the value, `#` starts a comment line.

`App#run` sets up logging and opens the main window (label `main`): it restores its placement and runs the page. The
window appears once the page has loaded (its `load` event and the fonts it uses), so its first frame shows the
rendered page; if the page doesn't load within 3 seconds, the window appears anyway. More windows open the same way,
see [Windows](#windows). If startup fails, the error is logged and shown in a native dialog, and the process exits
with 1.
`debug:` (default: on unless built with `--release`) enables the dev tools and debug logging. `workers:` (default 4)
is the number of threads for async handlers. `confirm_close: true` lets the page decide about closing its window,
see [Quitting](#quitting). The window options (`size:`, `min_size:`, `frameless:`, `color:`, `icon:`,
`confirm_close:`) are the main window's and the defaults for the others.

### Handlers

A handler is a block for a payload type, `handle(name, type) { |value| ... }`. The payload is parsed straight into
the type (`type.from_json`: `String`, `Int32`, `Array(Float64)`, a `JSON::Serializable` record, `JSON::Any` for any
JSON, `Nil` for none) and the result goes back with `to_json`. A payload that doesn't fit is answered with an
`ApiError` before the block runs. `Bytes` is binary both ways: the block gets the bytes the page sent (an
`ArrayBuffer` or typed array), and returning `Bytes` resolves the page's call to an `ArrayBuffer`. Neither is
converted to base64 or JSON, see [Wire format](#wire-format). Each name has one handler: `handle` raises
`ArgumentError` for a name that has one already, including those of the [built-in handlers](#built-in-handlers) and
[plugins](#plugins).

```crystal
record Point, x : Float64, y : Float64 do
  include JSON::Serializable
end

app.handle("length", Point) { |point| Math.sqrt(point.x ** 2 + point.y ** 2) }
app.handle("read", String, mode: :async) { |path| File.read(path).to_slice }  # an ArrayBuffer in the page
```

A second block parameter gets the `RadbasView::Call`: `call.window` is the window whose page called (see
[Windows](#windows)), `call.emit(data)` sends messages to the page's `onMessage` for this call (in order, before the result; thread safe, ignored once the handler returned), and `call.cancelled?`
is true once the page aborted the call (`signal`). The page doesn't wait for an aborted call, so the handler may
stop early; what it returns is dropped.

```crystal
app.handle("import", String, mode: :async) do |path, call|
  lines = File.read_lines(path)
  lines.each_with_index do |line, i|
    break if call.cancelled?
    call.emit({done: i, total: lines.size})
    store(line)
  end
  lines.size
end
```

`mode:` (a `RadbasView::HandlerMode`) sets where it runs:

- **sync** (default): runs on the UI thread, in the order the calls arrived, and blocks the UI while running. Keep it
  short. Anything touching a window must be sync, including dialogs and `App#open_window`: handlers never run inside
  the web view's message callback, so a modal loop is fine.
- **async**: runs on a worker thread (`Fiber::ExecutionContext::Parallel`), and the UI stays responsive. Must not touch
  a window; use `publish` for side effects, and `focus`, `close` or `request_close` of a `Window` (all thread safe).

Raise `RadbasView::ApiError` for expected failures; its message reaches JS. Any other exception is logged and passed
on with its message. One handler serves every window; one that needs the window takes it from the call:

```crystal
# with the dialog plugin, see Plugins: require "radbas-view/plugins/dialog"
app.handle("import", Nil) do |_, call|
  csv = RadbasView::Dialog::FileFilter.new("CSV", ["csv"])
  paths = RadbasView::Dialog.open(call.window, title: "Import", filters: [csv]) # modal to the window that called
  paths.try { |chosen| File.read_lines(chosen.first).size }
end
```

`run` blocks the main thread inside C, so plain `spawn` does not run while the app runs. Background work needs its
own execution context:

```crystal
app.on_start do
  Fiber::ExecutionContext::Isolated.new("clock") do
    loop do
      sleep 1.second
      app.publish("time", Time.utc.to_s("%H:%M:%S")) # onTopic('time', ...) in every window
    end
  end
end
```

`app.publish` goes to every window, `window.publish` to one. After a window closes, what goes to it (`publish`, the
results of its calls) is dropped.

### Windows

A window has a label, which identifies it while it's open and names the file its placement is kept in. `run` opens
`main`; `App#open_window` (UI thread: `on_start`, a sync handler, `app.dispatch { }`) or `windows.open()` in the page
open more. Opening a label that is open already brings that window to the front.

```crystal
app.handle("settings", Nil) do |_, call|
  app.open_window("settings", path: "index.html#/settings", size: {480, 360}, owner: call.window).label
end
app.on_window_open { |window| Log.info { "#{window.label} opened" } }  # before its page loads
app.on_window_close { |label| Log.info { "#{label} closed" } }
app.on_all_closed { }  # keep running without a window (default: quit)
app.window("settings").try &.focus
app.windows.each(&.request_close)
```

- Every window shows the embedded page. `path:` (default `index.html`) picks where: a hash route
  (`index.html#/settings`) or another page of a Vite multi-page build (`settings.html`). With `RADBAS_VIEW_DEV_URL`, the
  path is resolved against it.
- `title:` defaults to the app's name. `size:`, `min_size:`, `frameless:`, `color:` and `confirm_close:` default to
  those of `App.new`.
- An `owner:` window keeps this one above it (minimized with it on Windows, moved with it on macOS), and closing the
  owner closes it first, without asking its page.
- `Window#close` closes without asking, `#request_close` asks like the close button does (with `confirm_close`, the
  page decides), `#focus` brings it to the front. All three are thread safe.
- Each page gets the other windows' `window/opened`, `window/closed` and `window/focused` (`onWindowEvent()`).
- Closing the last window quits the app, unless `on_all_closed` is set: then the app keeps running without a window
  (on macOS, a click on the Dock icon opens `main` again) until `app.quit`.

## JS API

```ts
import { call, installDefaults, log, onAnyTopic, onCloseRequest, onTopic, onWindowEvent, onWindowState, publish, publishTo, quit, win, windows } from '@radbas/view';
import { dialog } from '@radbas/view/dialog'; // the plugins, see Plugins
import { openUrl } from '@radbas/view/shell';

installDefaults({ openUrl }); // once at startup, see below
await win.minmax();
const stop = onWindowState(s => console.log(s.maximized)); // also follows OS snapping / shortcuts
onCloseRequest(() => askToSave().then(ok => ok && win.close())); // with confirm_close, see Quitting
win.label; // 'main', or the label the window was opened with
await windows.open('settings', { path: 'index.html#/settings', size: [480, 360], owner: true }); // focuses an open one
await windows.list(); // [{ label, title, focused, owner }]
await windows.close('settings'); // like its close button; windows.focus(label) too
await publishTo('main', 'saved', { id: 1 }); // onTopic('saved', ...) in that window; publish() to every window
onWindowEvent(e => console.log(e.kind, e.label)); // 'opened' | 'closed' | 'focused'
await quit(); // asks every window to close, see Quitting
const name = await call<string>('greet', 'you'); // rejects with ApiError
const png = await call<ArrayBuffer>('thumbnail', await file.arrayBuffer()); // bytes both ways, no base64
const importing = new AbortController(); // importing.abort() rejects with an AbortError, the handler sees call.cancelled?
await call('import', path, { onMessage: p => console.log(p.done), signal: importing.signal });
onTopic<string>('time', t => console.log(t)); // app.publish("time", ...), returns the unsubscribe function too
onAnyTopic((topic, data) => console.log(topic, data)); // every publish to this window
await openUrl('https://example.com'); // system browser
const files = await dialog.open({ multiple: true, filters: [{ name: 'Images', extensions: ['png', 'jpg'] }] });
const target = await dialog.save({ defaultPath: '~/Documents/report.pdf' }); // null when cancelled
log('info', 'hello'); // app.log
```

`installDefaults({ openUrl? })` calls `forwardErrors()`, `disableZoom()`, `disableDrop()` and
`interceptLinks(openUrl)`, and in release builds also `disableHotkeys()` and `disableContextMenu()`. Each is exported
on its own too:

- `forwardErrors()` writes uncaught errors, unhandled rejections and `console.error` to the app log. Stops after
  100 messages.
- Following a link would replace the app with that page, which then still has `__call`. `interceptLinks(open?)`
  drops every navigation by a link and hands web and mail links to `open`: `openUrl` of the
  [shell plugin](#shell) opens them in the system browser, without it they go nowhere. `disableDrop()` stops dropped
  files and links from navigating.
- `disableZoom()` blocks page zoom: Ctrl / Cmd with + - 0, Ctrl + wheel and pinch. The window also switches the web
  view's own zoom off (WebView2 zoom and pinch, WebKitGTK touchpad pinch), in every build.
- `disableHotkeys()` blocks history navigation (Alt+Left / Right, the mouse back and forward buttons), reload,
  find and print. `disableContextMenu()` removes the right click menu. Debug builds keep both for the dev tools.

There are no dependencies. With RxJS, wrap the subscriptions (`new Observable(s => onTopic('time', v => s.next(v)))`)
and set `config.onUnhandledError = console.error`, so `forwardErrors()` logs RxJS errors with their details.

### Dev server

`pnpm dev` runs the page in a normal browser. There is no Crystal side there, so `@radbas/view/dev-bridge` stands
in for `__call` with the `window` handlers (maximize and restore are faked, `publish` reaches this page, opening a window
fails). Import it first and only in dev:

```ts
if (import.meta.env.DEV) {
  await import('@radbas/view/dev-bridge');
}
```

To use the real handlers with hot reload, point the app's window at the dev server: debug builds load the page from
`RADBAS_VIEW_DEV_URL` instead of the embedded one (release builds ignore it). The dev bridge sees the real `__call`
and stays out of the way. Only pages from that URL's origin can call Crystal.

```sh
(cd view && pnpm dev)                                          # terminal 1
RADBAS_VIEW_DEV_URL=http://localhost:5173 crystal run src/main.cr   # terminal 2
```

On Windows (PowerShell): `$env:RADBAS_VIEW_DEV_URL = 'http://localhost:5173'; crystal run src\main.cr`.
`embed_page` still needs a built page at compile time, so run `pnpm build` once first.

### Vite plugin

```ts
import { radbasView } from '@radbas/view/vite';
export default defineConfig({ plugins: [radbasView()] });
```

The build is Vite's own (code splitting, dynamic imports, assets as files, `public/`); the plugin only adds a
Content-Security-Policy to the built `index.html`. `RadbasView.embed_page` embeds every file of the build output,
binary ones included, and the web view serves them from the app's own origin (`radbas://app/` on Linux and
macOS, `https://radbas.localhost/` on Windows) and opens `index.html`. So the page has a real origin: localStorage works,
and uncaught errors arrive with their details. Options:

- `csp`: Content-Security-Policy directives to add or replace. The default allows the page's own files (`'self'`,
  plus data and blob URLs for images, fonts and media) and nothing remote: no remote scripts, styles, images or
  requests, no inline scripts. `radbasView({ csp: { 'img-src': "'self' data: blob: https:" } })` loosens it.
  `connect-src` always keeps `'self'`, large and binary calls need it. The dev server doesn't use the CSP.

### Wire format

- `__call(action, payload, { onMessage, signal })` resolves to the result, or rejects with `{ error: true, message }`
  when the handler failed, for every handler mode (a result that only looks like that resolves). The shard defines it
  before any page script. Each call has an id; ids start at a random offset per page load, so a late reply from
  before a reload is ignored. A call goes one of three ways, chosen per call:
  - posted: `{ id, action, payload }` as a string (a web view message), answered with `__reply(id, result, kind)`
    once the handler is done (kind 3 rejects with the handler's error).
  - `fetch` (Linux, macOS): `POST <origin>/__ipc/<id>/<action>` with the payload as the body (`application/json`,
    or `application/octet-stream` for bytes), answered with the response (status 500 for an error).
  - shared buffers (Windows, where `fetch` is slow for large bodies): the page posts `__send <id> <binary> <size>
    <action>`, gets a WebView2 shared buffer for the body, fills it and posts `__filled <id>`; the result comes in a
    buffer of its own (`sharedbufferreceived`, the status in its `additionalData`), and a binary result keeps it as
    its `ArrayBuffer`.

  Small JSON payloads are posted; bytes and JSON from 64 KB on go the third way the page has, `fetch` or shared
  buffers, which are faster for large calls and much faster for bytes (no base64). A posted call whose handler
  returns bytes or JSON from 64 KB on gets a number back and gets the result that way (`__result`). A page from
  elsewhere (`RADBAS_VIEW_DEV_URL`) posts every call, bytes as base64, except on Windows, where shared buffers work
  for it too. `window.__radbasIpc` tells whether the page has that third way.
- `__message(topic, data)` is called for `Api#publish`. Replies to posted calls and messages go out in the order
  they were sent, batched into one script per event loop iteration, which ends with `__batch(n)`. A `fetch` or
  shared buffer reply names the batch with the handler's messages (`X-Radbas-Batch`), and the call settles once
  the page has seen it:
  either way, what a handler published arrives before its result. Values from 1 KB on go as `JSON.parse('...')`,
  the web view parses that much faster than a large JS literal.
- `call.emit` calls `__channel(id, data)` in the same batches, so a call's messages also arrive before its result.
  Aborting a call's `signal` posts `{ cancel: id }`.
- `window.__debug` is true in debug builds, `window.__radbasView` is the shard's version, `window.__radbasWindow` the
  window's label. `@radbas/view` warns (console and app log) when its own version differs.

## Built-in handlers

### `window`

Controls the window that called. Payload is one of:

| Payload              | Description                                                 |
| -------------------- | ----------------------------------------------------------- |
| `drag`               | start moving the window, call on `pointermove` while pressed |
| `resize:<edge>`      | start resizing, `<edge>` is `n s e w ne nw se sw`           |
| `minmax`             | toggle maximized                                            |
| `minimize`           |                                                             |
| `maximize`           |                                                             |
| `restore`            |                                                             |
| `close`              | close the window, no question asked (the last one quits)     |
| `state`              | `{ frameless, maximized, platform }`                        |

The window doesn't push state changes. `onWindowState` asks for `state` again after every page `resize`,
which every maximize / restore causes, including ones done by the OS.

### `window/*`, `app/quit`

| Action         | Payload                                                     | Result                     |
| -------------- | ----------------------------------------------------------- | -------------------------- |
| `window/open`  | `{ label, path?, title?, size?, minSize?, frameless?, color?, owner?, confirmClose? }`, `owner` a label or `true` (the caller) | `{ label }` |
| `window/close` | a label, null for the caller: another window is asked like with its close button, the caller closes | null |
| `window/focus` | a label, null for the caller                                 | null                       |
| `window/list`  | none                                                        | `[{ label, title, focused, owner }]`, in the order they opened |
| `window/publish` | `{ to?, topic, data }`: `__message(topic, data)` in window `to`, or every window | null |
| `app/quit`     | none: asks every window to close, see [Quitting](#quitting) | null                       |

An unknown label or an invalid option is an `ApiError`. The app publishes `window/opened`, `window/closed` and
`window/focused` with `{ label }` to every window.

### `log`

Payload is `{ level, message }`, `level` one of `debug info warn error`. Writes to the app log (`log()`). Messages
are cut to 8000 characters.

## Plugins

A plugin is a feature the app opts into: a Crystal API that works without a page, a handler that makes it callable
from the page, and a typed wrapper in `@radbas/view/<name>`. The shard ships `dialog` and `shell`; nothing of a
plugin is compiled in or callable from the page until the app requires and uses it:

```crystal
require "radbas-view"
require "radbas-view/plugins/dialog"
require "radbas-view/plugins/shell"

app.use(RadbasView::Dialog::Handler.new) # dialog.open() / .save() from '@radbas/view/dialog'
app.use(RadbasView::Shell::Handler.new)  # openUrl() from '@radbas/view/shell'
```

### Writing a plugin

An app's own plugins work the same way, and the shipped ones use nothing an app can't. A plugin includes
`RadbasView::Plugin` and registers its handlers with `app.handle` in `register(app)`; `app.use` calls it once. Name
its handlers `<plugin>/<action>`: a name that is taken raises `ArgumentError`, so a plugin can't be used twice either.

```crystal
class Clipboard
  include RadbasView::Plugin

  def register(app : RadbasView::App) : Nil
    app.handle("clipboard/read_text", Nil) { |_, call| Clipboard.read_text(call.window) }
    app.handle("clipboard/write_text", String) { |text, call| Clipboard.write_text(call.window, text) }
  end

  # the Crystal API, usable without the page
  def self.read_text(window : RadbasView::Window) : String?
    # ... platform code, picked with {% if flag?(:windows) %} ... {% end %}
  end

  def self.write_text(window : RadbasView::Window, text : String) : Nil
    # ...
  end
end

app.use(Clipboard.new)
```

Platform code gets the native window from `window.native_handle`: a `GtkWindow*` (Linux), `NSWindow*` (macOS) or
`HWND` (Windows). Use it on the UI thread (a sync handler) only; it raises once the window is closed. The page side
is a wrapper around `call()`:

```ts
import { call } from '@radbas/view';

export const clipboard = {
  readText: () => call<string | null>('clipboard/read_text'),
  writeText: (text: string) => call<null>('clipboard/write_text', text),
};
```

### `dialog`

`dialog/open` and `dialog/save`: native file dialogs (`dialog.open()`, `dialog.save()`), modal to the window that
called; one at a time in the whole app (a second one is an `ApiError`). Payload (all optional):
`{ title, defaultPath, filters: [{ name, extensions }], multiple, directory }`; `multiple` and `directory` (pick
folders) only for `open`, `save` rejects them. `defaultPath` is a directory to start in, or a file: start in its
directory, and `save` suggests its name. `~` is expanded. Extensions may start with a dot and otherwise only contain
letters, digits, `_`, `+` and `-`.

`open` returns the absolute paths, `save` the path (it asks before overwriting), both null when cancelled. The page
only gets the path: reading or writing the file is up to the app's own handlers, there is no built-in file access.
In Crystal, the same dialogs are `RadbasView::Dialog.open(window, ...)` and `.save(window, ...)` (with the same
options as keyword arguments), called from a sync handler, see [Handlers](#handlers). They work without the handler
being registered; a second dialog raises `Dialog::AlreadyOpen`.

| Platform | Dialog                                                                                    |
| -------- | ----------------------------------------------------------------------------------------- |
| Windows  | `IFileOpenDialog` / `IFileSaveDialog`                                                     |
| Linux    | `GtkFileChooserNative` as a separate window: the desktop portal where there is one (Flatpak, KDE), GTK otherwise |
| macOS    | `NSOpenPanel` / `NSSavePanel` as a separate panel (not a sheet); no filter menu, the extensions of all filters are allowed |


`<input type="file">` works too, but only gives the page the file contents, not the path.

### `shell`

`shell/open_url`: the payload is an `http(s)` or `mailto` URL, opened in the system browser / mail client
(`openUrl()`). Other schemes are refused. In Crystal: `RadbasView::Shell.open_url(url, window?)`, which refuses them
too (`Shell.allowed?`). Pass `openUrl` to `installDefaults` to open the links the page follows.

## Building an app

`bin/radbas-view build` (`bin\radbas-view.bat build` on Windows) builds the page (`pnpm install`, `pnpm build` in
`view/`, embedded at compile time) and then the app in release mode. It reads name, id and bundle id from
`radbas-view.env` and the version from `shard.yml`. The icon is `src/assets/app.png` (Linux, macOS bundle) and
`src/assets/app.ico` (Windows exe), ideally from a 1024px source for the macOS bundle. Run `shards install` before
the first build; the script doesn't, because that would replace the script while it runs.

### Linux

Needs the GTK 3 and WebKitGTK development packages:

- Arch: `pacman -S gtk3 webkit2gtk-4.1`
- Debian / Ubuntu: `apt install libgtk-3-dev libwebkit2gtk-4.1-dev`
- Fedora: `dnf install gtk3-devel webkit2gtk4.1-devel`

The build gives `build/<id>`, `build/<id>.desktop` and `build/<id>.png`. To install for the current user (Wayland
takes the window icon and name from the `.desktop` file):

```sh
install -Dm755 build/my-app ~/.local/bin/my-app
install -Dm644 build/my-app.desktop ~/.local/share/applications/my-app.desktop
install -Dm644 build/my-app.png ~/.local/share/icons/hicolor/64x64/apps/my-app.png
```

### macOS

Needs the Xcode command line tools (`xcode-select --install`). The build gives `build/<name>.app`, signed ad-hoc,
which is enough to run it locally. Distributing it needs a Developer ID certificate and notarization.

### Windows

Nothing to build besides the app: the web view talks to the Microsoft Edge WebView2 Runtime directly (no
`WebView2Loader.dll` needed; if a `WebView2Loader.dll` is next to the exe, it is used instead).

```bat
bin\radbas-view.bat build                :: -> build\<id>.exe
```

The exe icon and version info (Properties → Details) need `rc.exe` from the Windows SDK; run the build from a
Developer Command Prompt. Without it the build still works, just without an icon and version in Explorer. The
resource script is `assets/app.rc` in this shard.

Without the WebView2 Runtime (preinstalled on Windows 11, not always on Windows 10) the app shows an error dialog
and exits.

## Logs and state

Logs and the window placements go to `$XDG_STATE_HOME/<id>` (`~/.local/state/<id>`) on Linux,
`~/Library/Application Support/<id>` on macOS and `%LOCALAPPDATA%\<id>` on Windows (`App#state_dir`):

- `app.log`: Crystal `Log` output, plus page errors (via `forwardErrors()`). Moved to `app.log.1` on start once it's
  over 1 MB; the size is only checked then. The page can add at most 100 errors per run. Also on stderr, except in
  Windows release builds.
- `window`, `window-<label>`: size, position and maximized state of the main window and the others, restored when a
  window with that label opens. Wayland doesn't let apps place windows, so only the size is restored there.
- `WebView2` (Windows): the web view's profile (cache, localStorage).

On Linux and macOS the web view keeps its profile where WebKit puts it: `~/Library/WebKit/<bundle id>` on macOS
(the binary's name when it isn't bundled), WebKit's default data and cache folders under `$XDG_DATA_HOME` /
`$XDG_CACHE_HOME` on Linux.

## Quitting

A window closes through the close button, Alt+F4, Cmd+W, `win.close()`, `windows.close()` and `Window#close`; its
placement is saved first. Once it's gone, its async handlers can't talk to it any more. The app quits when the last
window closed (unless `on_all_closed` keeps it running), and when asked to quit: Cmd+Q, Dock "Quit", `quit()` in the
page, `App#quit`. Quitting asks every window to close, the way its close button does, and ends once all closed.

With `confirm_close: true` (for one window: `confirmClose` of `windows.open()`), closing asks the page first, e.g.
about unsaved changes. The page subscribes with `onCloseRequest` and closes its window with `win.close()` when it's
fine with it:

```ts
onCloseRequest(() => {
  if (!dirty || confirm('Discard your changes?')) {
    win.close();
  }
});
```

`onCloseRequest` tells the app at once that the page is asking. A page that doesn't answer within 2 seconds (it
hangs, or never subscribed) is closed anyway, so a broken page can't keep its window open. A page that keeps its
window open stops a quit. If a page crashes, the app shows an error and closes its window without asking (see
DESIGN.md, Crashes).

## macOS menu

`NativeWindow.install_menu` adds the app, Edit and Window menus, once for the app (Close and Minimize act on the
focused window). Without an Edit menu, Cmd+C / Cmd+V etc. don't
reach the web view.

## Frameless window

Opt-in via `frameless: true`. The page then has to draw its own title bar (the template's `Titlebar` component).

| Platform | Title bar                      | Resizing                                              |
| -------- | ------------------------------ | ----------------------------------------------------- |
| Windows  | removed                        | native on left/right/bottom, top via `resize:n` etc. (done by the `Titlebar` component) |
| Linux    | removed, GTK shadow and rounded corners kept (theme radius) | native (GTK client side decorations)    |
| macOS    | transparent, traffic lights kept | native                                              |

`color:` sets the window and web view background, and the caption/border color on Windows 11. Keep it in sync with
the page background: on a resize or maximize every web view (WebKitGTK, WKWebView, WebView2) briefly shows its last
frame at the old size and fills the rest with this color, and it fills the window until the first frame is there.

## Working on the framework

`template/` is also the test app. Its shard depends on the repo via `path: ..`, and its page is in the pnpm
workspace at the root together with `js/` (`"@radbas/view": "workspace:^"`). Changes to `src/` or `js/`
show up there without publishing anything.

```sh
pnpm install                # root: js/ and template/view/
shards install              # root: ameba for the specs and linting
crystal spec                # shard specs
bin/cross-check             # type-checks the macOS and Windows code too (no Mac or Windows needed)
shards build ameba && bin/ameba
pnpm typecheck && pnpm lint # both packages
pnpm test                   # js/: the Vite plugin and the bridge script (js/inject/bridge.js)
crystal run spec/manual/bridge_smoke.cr   # needs a display: the bridge in a real window
crystal run spec/manual/windows_smoke.cr  # needs a display: opening, closing and talking between windows
crystal run spec/manual/leak_smoke.cr     # needs a display: what a window holds on to after its calls and close

cd template
shards install
crystal run src/main.cr     # debug build: dev tools (F12, right click → Inspect), debug log
bin/radbas-view build       # release build
```

`bin/cross-check` type-checks the specs, `spec/manual/` and the template for Linux, macOS (arm64, x86_64) and Windows
without linking: it catches compile errors in the other platforms' code, but only in code that is called, and the app
still has to run on each platform.

`crystal run` embeds `view/dist` too, so rebuild the page (`pnpm build` in `template/view/`) after changing it.

Inside the repo, `@radbas/view` resolves to `js/src/*.ts` directly. A published package uses `js/dist/`
(`publishConfig` in `js/package.json`, built by `prepack`).

### Design

[DESIGN.md](DESIGN.md) describes how the shard is laid out (the layers, the three web views, the platform code)
and why things are the way they are. Read it before changing `src/`, and add to it when a decision changes.

### Releasing

The shard and `@radbas/view` share one version: bump `shard.yml` and `js/package.json` together
(`crystal spec` checks they match), tag the commit for shards, and `pnpm publish` in `js/` (to npm or a private
registry).
