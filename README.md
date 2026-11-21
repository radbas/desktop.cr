# radbas View

## Webview

This uses:

https://github.com/webview/webview

via the Crystal bindings https://github.com/naqvis/webview

Needs Crystal >= 1.22.

## Build

`build.sh` / `build.bat` build the page first (`view/dist/*` is embedded at compile time), then the app.

Name, id and bundle id are in `src/app_info.cr`, the version in `shard.yml`. `build.sh` and `build.bat` read them
from there.

The icon is `src/assets/app.png` (Linux, macOS bundle) and `src/assets/app.ico` (Windows exe). Both are 64px;
replace them with your own, ideally from a 1024px source for the macOS bundle.

### Linux

Needs the GTK 3 and WebKitGTK development packages:

- Arch: `pacman -S gtk3 webkit2gtk-4.1`
- Debian / Ubuntu: `apt install libgtk-3-dev libwebkit2gtk-4.1-dev`
- Fedora: `dnf install gtk3-devel webkit2gtk4.1-devel`

```sh
./build.sh        # -> build/<id>, build/<id>.desktop, build/<id>.png
```

To install for the current user (Wayland takes the window icon and name from the `.desktop` file):

```sh
install -Dm755 build/radbas-view ~/.local/bin/radbas-view
install -Dm644 build/radbas-view.desktop ~/.local/share/applications/radbas-view.desktop
install -Dm644 build/radbas-view.png ~/.local/share/icons/hicolor/64x64/apps/radbas-view.png
```

### macOS

Needs the Xcode command line tools (`xcode-select --install`).

```sh
./build.sh        # -> build/<name>.app
```

The bundle is signed ad-hoc, which is enough to run it locally. Distributing it needs a Developer ID certificate
and notarization.

### Windows

Build webview with cmake:

```bat
set PATH=C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;%PATH%

# config
cmake -B build -A x64 -DWEBVIEW_BUILD_SHARED_LIBRARY=ON

# build
cmake --build build --config Release
```

copy webview\build\core\Release\webview.lib to <your crystal installation>\lib
copy webview\build\core\Release\webview.dll to directory with your program

You can also use webview_static.lib
copy webview\build\core\Release\webview_static.lib to <your crystal installation>\lib

change in shard naqvis/webview `@[Link("webview_static")]` in webview/src/lib.cr

```bat
set WEBVIEW_DLL=C:\path\to\webview.dll   :: optional, copied next to the exe
build.bat                                :: -> build\<id>.exe
```

The exe icon and version info (Properties → Details) need `rc.exe` from the Windows SDK; run `build.bat` from a
Developer Command Prompt. Without it the build still works, just without an icon and version in Explorer.

Without the WebView2 Runtime (preinstalled on Windows 11, not always on Windows 10) the app shows an error dialog
and exits.

### Development

`crystal run src/main.cr` builds without `--release`, which enables the dev tools (F12 or right click → Inspect,
both blocked in release builds) and debug logging. It embeds `view/dist` too, so rebuild the page (`pnpm build` in
`view/`) after changing it.

`pnpm dev` (in `view/`) runs the page in a normal browser. There is no Crystal side there, so
`view/src/lib/dev-bridge.ts` stands in for `__call` with the `window` handler (maximize and restore are faked).
It's only loaded in dev and isn't part of the build.

`crystal spec` runs the tests.

`shards build ameba && bin/ameba` lints the Crystal sources, `pnpm lint` (in `view/`) the page.
`pnpm build` type-checks first (`pnpm typecheck` on its own).

The built `index.html` gets a Content-Security-Policy (see `vite.config.ts`): no remote scripts, styles, images or
requests. Loosen it there if the page needs them. The dev server doesn't use it.

## Logs and state

Logs and the window placement go to `$XDG_STATE_HOME/<id>` (`~/.local/state/<id>`) on Linux,
`~/Library/Application Support/<id>` on macOS and `%LOCALAPPDATA%\<id>` on Windows (`AppDirs.state`):

- `app.log`: Crystal `Log` output, plus page errors (uncaught errors, unhandled rejections, unhandled RxJS errors,
  `console.error`, via `forwardErrors()` in `lib/window`). Moved to `app.log.1` on start once it's over 1 MB; the size
  is only checked then. The page can add at most 100 messages per run, each cut to 8000 characters. Also on stderr,
  except in Windows release builds.
- `window`: size, position and maximized state, restored on start. Wayland doesn't let apps place windows, so only
  the size is restored there.

In WebKit (Linux, macOS), uncaught errors in the page show up only as "Script error.": a page loaded with
`view.html` has an opaque origin, and WebKit hides the details. Rejections and `console.error` are logged in full.

If startup fails, the error is logged and shown in a native dialog.

## Quitting

Every way out (close button, Alt+F4, Cmd+W, Cmd+Q, Dock "Quit", `win.close()`) goes through `quit` in
`src/main.cr`, which saves the window placement first. Once the window is gone, `AppApi#close` stops async handlers
from talking to the view.

## macOS menu

`NativeWindow#install_menu` adds the app, Edit and Window menus. Without an Edit menu, Cmd+C / Cmd+V etc. don't
reach the web view.

## Frameless window

Opt-in via `FRAMELESS` in `src/main.cr`. The page then has to draw its own title bar.

| Platform | Title bar                      | Resizing                                              |
| -------- | ------------------------------ | ----------------------------------------------------- |
| Windows  | removed                        | native on left/right/bottom, top via `resize:n` etc. (done by the `Titlebar` component) |
| Linux    | removed, GTK shadow kept       | native (GTK client side decorations)                  |
| macOS    | transparent, traffic lights kept | native                                              |

`COLOR` in `src/main.cr` sets the window and web view background, and the caption/border color on Windows 11. Keep it
in sync with the page background in `view/src/global.css`: on a resize or maximize every web view (WebKitGTK, WKWebView,
WebView2) briefly shows its last frame at the old size and fills the rest with this color.

## JS API

Use `view/src/lib/api.ts` instead of the raw globals:

```ts
import { call, log, openUrl, win, windowState$ } from './lib/api';
import { topic$ } from './lib/bridge';

await win.minmax();
windowState$.subscribe(s => console.log(s.maximized)); // also follows OS snapping / shortcuts
const file = await call<{ data: string; type: string }>('fs/load_file', 'app.js'); // rejects with ApiError
topic$<string>('time').subscribe(t => console.log(t)); // AppApi#publish("time", ...)
await openUrl('https://example.com'); // system browser
log('info', 'hello'); // app.log
```

### Handlers

```crystal
api.register_handler("window", WindowHandler.new(window, quit))  # sync
api.register_handler("slow", SlowHandler.new, async: true)         # async
```

- **sync** (default): runs on the UI thread and blocks it while running. Keep it short. Anything touching the
  view or `NativeWindow` must be sync.
- **async**: runs on a worker thread (`Fiber::ExecutionContext::Parallel`), and the UI stays responsive. Must not touch
  the view or `NativeWindow`; use `api.publish` for side effects (thread safe).

Raise `ApiError` for expected failures; its message reaches JS. Any other exception is logged and passed on with its message.

After `AppApi#close` (on quit), `publish` and async results are dropped.

### Wire format

- `__call(action, payload, id?)` resolves to the result or `{ error: true, message }`. For async handlers it
  resolves to `{ __pending: true }` and the result follows via `__settle(id, result)`.
- `__message(topic, data)` is called for `AppApi#publish`.

### `window`

Payload is one of:

| Payload              | Description                                                 |
| -------------------- | ----------------------------------------------------------- |
| `drag`               | start moving the window, call on `pointermove` while pressed |
| `resize:<edge>`      | start resizing, `<edge>` is `n s e w ne nw se sw`           |
| `minmax`             | toggle maximized                                            |
| `minimize`           |                                                             |
| `maximize`           |                                                             |
| `restore`            |                                                             |
| `close`              | quit the app                                                |
| `state`              | `{ frameless, maximized, platform }`                        |

The window doesn't push state changes. `windowState$` asks for `state` again after every page `resize`,
which every maximize / restore causes, including ones done by the OS.

### `fs/load_file`

Payload is a file name, returns `{ data, type }`.

### `log`

Payload is `{ level, message }`, `level` one of `debug info warn error`. Writes to the app log (`log()` in `lib/api`).

### `shell/open_url`

Payload is an `http(s)` or `mailto` URL, opened in the system browser / mail client (`openUrl()` in `lib/api`).
Other schemes are refused.

Following a link would replace the app with that page, which then still has `__call`. So `interceptLinks()`
(`lib/window`) opens web and mail links this way and drops every other navigation, and `disableDrop()` stops dropped
files and links from navigating. `disableHotkeys()` blocks history navigation (Alt+Left / Right, the mouse back and
forward buttons), reload, find, print and zoom.
