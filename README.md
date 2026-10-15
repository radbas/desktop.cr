# radbas View

## Webview

This uses:

https://github.com/webview/webview

via the Crystal bindings https://github.com/naqvis/webview

Needs Crystal >= 1.22.

## Build

The page has to be built **before** the app: `view/dist/*` is embedded at compile time, and `build.sh` /
`build.bat` don't build it. If you skip this step, the app silently embeds an old `dist`, or fails to compile
when there is none.

```sh
cd view && pnpm install && pnpm build && cd ..
```

### Linux

Needs the GTK 3 and WebKitGTK development packages:

- Arch: `pacman -S gtk3 webkit2gtk-4.1`
- Debian / Ubuntu: `apt install libgtk-3-dev libwebkit2gtk-4.1-dev`
- Fedora: `dnf install gtk3-devel webkit2gtk4.1-devel`

```sh
./build.sh        # -> build/app
```

### macOS

Needs the Xcode command line tools (`xcode-select --install`).

```sh
./build.sh        # -> build/app
```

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
build.bat         :: -> build\main.exe
```

### Development

`crystal run src/main.cr` builds without `--release`, which enables the dev tools. It embeds `view/dist` too,
so rebuild the page after changing it.

`pnpm dev` (in `view/`) runs the page in a normal browser. There is no Crystal side there, so
`view/src/lib/dev-bridge.ts` stands in for `__call` with the `window` handler (maximize and restore are faked).
It's only loaded in dev and isn't part of the build.

`crystal spec` runs the tests.

`shards build ameba && bin/ameba` lints the Crystal sources, `pnpm lint` (in `view/`) the page.
`pnpm build` type-checks first (`pnpm typecheck` on its own).

The built `index.html` gets a Content-Security-Policy (see `vite.config.ts`): no remote scripts, styles, images or
requests. Loosen it there if the page needs them. The dev server doesn't use it.

## Frameless window

Opt-in via `FRAMELESS` in `src/main.cr`. The page then has to draw its own title bar.

| Platform | Title bar                      | Resizing                                              |
| -------- | ------------------------------ | ----------------------------------------------------- |
| Windows  | removed                        | native on left/right/bottom, top via `resize:n` etc. (done by the `Titlebar` component) |
| Linux    | removed, GTK shadow kept       | native (GTK client side decorations)                  |
| macOS    | transparent, traffic lights kept | native                                              |

`COLOR` sets the caption/border color (Windows 11) or the window background (macOS).

## JS API

Use `view/src/lib/api.ts` instead of the raw globals:

```ts
import { call, win, windowState$ } from './lib/api';
import { topic$ } from './lib/bridge';

await win.minmax();
windowState$.subscribe(s => console.log(s.maximized)); // also follows OS snapping / shortcuts
const file = await call<{ data: string; type: string }>('fs/load_file', 'app.js'); // rejects with ApiError
topic$<string>('time').subscribe(t => console.log(t)); // AppApi#publish("time", ...)
```

### Handlers

```crystal
api.register_handler("window", WindowHandler.new(view, window))  # sync
api.register_handler("slow", SlowHandler.new, async: true)        # async
```

- **sync** (default): runs on the UI thread and blocks it while running. Keep it short. Anything touching the
  view or `NativeWindow` must be sync.
- **async**: runs on a worker thread (`Fiber::ExecutionContext::Parallel`), and the UI stays responsive. Must not touch
  the view or `NativeWindow`; use `api.publish` for side effects (thread safe).

Raise `ApiError` for expected failures; its message reaches JS. Any other exception is logged and passed on with its message.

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

### `shell/open_url`

Payload is an `http(s)` or `mailto` URL, opened in the system browser / mail client (`openUrl()` in `lib/api`).
Other schemes are refused.

Following a link would replace the app with that page, which then still has `__call`. So `interceptLinks()`
(`lib/window`) opens web and mail links this way and drops every other navigation, and `disableDrop()` stops dropped
files and links from navigating.
