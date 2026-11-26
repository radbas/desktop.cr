# Design

How the shard is built and why. For using it, see the [README](README.md).

radbas View talks to the platform's own web view directly: WebKitGTK on Linux, WKWebView on macOS, WebView2 on
Windows. There is no C or C++ library in between. It started out on the `webview` shard (naqvis/webview over the C++
webview/webview 0.12), which was replaced by its own layer. [webview/webview](https://github.com/webview/webview)
(commit `f244320`, `core/include/webview/detail/`) was the reference for the platform calls; files ported closely from
it keep a credit line.

## Layout

The repo has three parts: the `radbas-view` shard (`src/`), the `@radbas/view` npm package for the page (`js/`) and
the starter app, which is also the test app (`template/`). The shard and the package always share one version.

`src/radbas-view/` is split into layers. Each layer only uses the ones above it:

| Layer    | Files                                           | What                                                                                     |
| -------- | ----------------------------------------------- | ---------------------------------------------------------------------------------------- |
| platform | `platform/*.cr`                                 | C bindings (GTK, WebKitGTK, AppKit / ObjC, Win32, COM, WebView2) and the FFI helpers they need (`ObjC.send`, `Com.callback`), no app logic |
| web view | `web_view.cr`, `web_view/*.cr`                  | creates the window and the browser: event loop, dispatch, serves the page, takes calls, bridge script, close requests from the OS |
| window   | `native_window.cr`, `native_window/*.cr`        | window chrome on `WebView#window`: frameless, drag / resize, placement, dialogs; never the browser |
| bridge   | `api.cr`, `api_router.cr`, `call.cr`, `handler/*.cr` | calls, replies, `publish` and typed handlers on `WebView`; the built-in handlers on `NativeWindow` |
| app      | `app.cr`, `app_*.cr`, `page*.cr`, `ui_thread.cr` | puts it together: `App#run`                                                              |

Ownership follows from who creates what. `WebView` creates the native window and the browser in it, so it owns
everything that comes from them: the event loop, the OS close event, the browser's background and zoom, the
page and the calls. `NativeWindow` only gets `WebView#window` (a `GtkWindow*`, `NSWindow*` or `HWND`) and adds the
chrome around the browser. It never touches the browser itself. `Api` sits on `WebView`'s message and request
callbacks and doesn't know about the window. The built-in handlers get the `NativeWindow` they need from `App`.

The platform split is the same in both middle layers. `web_view.cr` and `native_window.cr` hold the shared part
and, in their header comment, the list of what a platform file implements. Below them is one file per platform
(`gtk.cr`, `cocoa.cr`, `win32.cr`), picked at compile time by `flag?`. Shared code calls platform code only through
that list. Platform code calls back into a few protected methods (`drain`, `receive`, `answer`, `stopped`,
`close_requested`). The rules that must be the same everywhere live in those shared methods: which origin may talk
to Crystal, what a request for a file gets, when a call is complete. A backend only does the native plumbing.

`platform/` holds bindings and the FFI helpers that make them usable (calling through a vtable or `objc_msgSend`, a
COM object made in Crystal), but no decisions, so both middle layers can use it without reaching into each other's
folders.
One exception stays on purpose. On Linux, the rounded corners of a frameless window override WebKitWebView's class
`draw` handler to clip it. That's window chrome that needs the web view's class, not the instance, so it lives in
`NativeWindow`.

## The three web views

|                        | Linux                                     | macOS                                          | Windows                                         |
| ---------------------- | ----------------------------------------- | ---------------------------------------------- | ----------------------------------------------- |
| window / browser       | `GtkWindow` / `WebKitWebView`             | `NSWindow` / `WKWebView`                       | `HWND` / `ICoreWebView2Controller`              |
| event loop             | `g_main_loop_run`                         | `[NSApp run]`                                  | `GetMessageW` loop                              |
| page origin            | `radbas://app/` (custom scheme)           | `radbas://app/` (`WKURLSchemeHandler`)         | `https://radbas.localhost/` (`WebResourceRequested`) |
| page posts with        | `webkit.messageHandlers.radbas`           | `webkit.messageHandlers.radbas`                | `chrome.webview.postMessage`                    |
| large and binary calls | `fetch` to the scheme                     | `fetch` to the scheme                          | shared buffers (`ICoreWebView2_17`), else `fetch` |
| `wake` (any thread)    | `g_idle_add_full`                         | `CFRunLoopSource` in the common modes          | `WM_APP` to a message-only window               |
| OS close event         | `delete-event`                            | `windowShouldClose:`, `applicationShouldTerminate:` | `WM_CLOSE`                                 |
| profile                | WebKit's default, under `$XDG_DATA_HOME` / `$XDG_CACHE_HOME` | `~/Library/WebKit/<bundle id or binary>` | `<state dir>\WebView2`                      |

## Threads

All UI work happens on the main thread, the UI thread. AppKit only works there, so `ui_thread.cr` records the
thread while it loads, before any of the app's code runs, and `App#run` raises anywhere else. The event loop
runs on the main fiber with native frames on its stack (`WebView#run` → C → callback). If Crystal's monitor
detached the scheduler during a blocking syscall, that fiber would resume on another thread and the toolkit would
crash. So the `Fiber.syscall` override in `ui_thread.cr` lets the UI thread simply block. That costs nothing,
since it doesn't run other fibers while inside the event loop anyway.

Other threads reach the UI thread through `WebView#dispatch`. It pushes a proc onto the `DispatchQueue`. The first
push after a `drain` calls the platform's `wake`, and the UI thread then runs everything queued in one `drain`.
Async handlers run on a `Fiber::ExecutionContext::Parallel` (`workers:` threads). Plain `spawn` doesn't run while
the window is open, which is why `show_when_ready`'s timeout and the app's background work use their own
execution contexts.

Every call is dispatched, sync ones too. The message callback only parses the message and queues the call.
Handlers that run modal loops (dialogs, `win.drag`, `win.resize`) would otherwise run them inside the web view's
callback. WebView2 warns about that reentrancy, and every handler author would have to know which calls are
affected. That costs one loop iteration per call (1,000 sequential calls took ~70 ms either way on macOS).

A dialog runs a nested event loop, and calls and `publish` keep arriving during it. A second file dialog would
stack on top of the first, so `NativeWindow` refuses it (`DialogOpen`, an `ApiError` in the page). macOS needs
the run loop source in the common modes for this: main-queue blocks (`dispatch_async_f`, used at first) don't nest,
so every call and `publish` waited until the dialog closed.

## Startup and quitting

`App#run` creates the `WebView` hidden and sets everything up before the first frame: size, zoom, background,
frameless style, icon, menu, restored placement. Then it registers the handlers, loads the page and calls
`show_when_ready`. The bridge posts `WebView::READY` once the page's `load` event fired and `document.fonts.ready`
resolved, and `receive` shows the window then. If the page never loads, the window is shown after
`App::SHOW_TIMEOUT` (3 s) anyway. Showing it right after `load` gave an empty frame in the app color until the
page's scripts had run. Waiting for the first paint isn't possible, because a hidden web view doesn't paint on any
platform (`requestAnimationFrame` doesn't run). Debug logs give the startup times since `App#run`.

Every way to quit runs the same path. The OS close event (see the table) goes to `WebView#close_requested`, which
calls `on_close_request`. `App` sets that to its quit, as it does for the `window` handler's `close`. The quit
saves the placement while the window still exists, then calls `WebView#terminate`. After `run` returns, `Api#close`
closes the outbox, so nothing reaches the view any more: async results and `publish` are dropped. Then `destroy`
lets go of every call not answered yet (`drop_requests`) and tears the window down.

## Crashes

A web view runs the page in a process of its own, which can crash or be killed (out of memory, a driver, an
injected overlay). Every backend reports it to `WebView#process_gone` (WebKitGTK: `web-process-terminated`,
WKWebView: `webViewWebContentProcessDidTerminate:`, WebView2: `ProcessFailed`), and the shared code decides: the
page is reloaded once; a second crash within 10 s, or a browser that's gone altogether (WebView2's browser
process), goes to `on_crash`. `App` logs it, shows an error dialog and quits the normal way, so the placement is
saved. Without that, the window stayed empty, and a frameless one couldn't even be closed.

## The page

`RadbasView.embed_page` runs `page_files.cr` at compile time. It reads every file of the built page and prints
them as string literals, which turn into `Bytes` (fast to compile, no decoding at startup, unlike `Bytes.literal`
or base64). The web view serves them from the app's own origin. Before, webview's `set_html` gave the page a `null`
origin: localStorage threw `SecurityError`, WebKit reported uncaught errors only as "Script error.", and WebView2
had a 2 MB limit. `load`, the file lookup and the 404 / 500 answers (`serve`, `WebView.resource`) are shared. So
are the MIME types for `.html`, `.js`, `.mjs` and `.css`, which are registered in `web_view.cr`, so `MIME` doesn't
ask the system. Backends only implement `navigate` and the native request and response.

Only the loaded page may talk to Crystal. Anything the web view navigates to could post or fetch too, so `receive`
and `take_call` check the source against the origin `load` opened. The source is the main frame's URL on every
platform: WebKitGTK's view URI, the task's `mainDocumentURL` on macOS (custom scheme requests have no `Origin`
header there) and WebView2's `Source`. Frames are blocked by the CSP.

Debug builds (`DEBUG`, decided at compile time) load the page from `RADBAS_VIEW_DEV_URL` if it's set. The Vite dev
server then runs in the app's window with the real handlers and hot reload, and its origin is the one allowed to
talk. Release builds ignore it, even with `debug: true`.

The Vite plugin leaves the build alone. Vite builds from `index.html` and writes its own `/assets/...` tags with
`crossorigin`, and these work under the app's origin. The plugin only adds the CSP `<meta>`, after `<meta charset>`
(or right after `<head>`). `connect-src` always keeps `'self'`, because large calls are `fetch` requests to the
page's own origin.

## The bridge

The wire format is in the README under [Wire format](README.md#wire-format). This section covers why it looks
that way.

There is one channel instead of webview's binding per function. The page's `__call` (`WebView::BRIDGE`, installed
before any page script) gives each call an id. Crystal answers once, whenever the handler is done. A call goes one
of three ways, chosen per call in the page:

- **posted**: `{ id, action, payload }` as a web view message, answered with `__reply` in an `eval`. This is the
  fastest way for small calls. The payload stays JSON text (`PullParser#read_raw`) until the handler's type parses it.
- **`fetch`** (Linux, macOS): `POST <origin>__ipc/<id>/<action>` with the payload as the body, raw bytes or JSON,
  answered with the response. WebKitGTK keeps a ref on the request and WKWebView retains the task until
  `WebView#finish`. `answer` never completes a call itself, so every backend defers the same way.
- **shared buffers** (Windows): through `WebResourceRequested`, 10 MB of bytes took 170 ms to Crystal and 110 ms
  back (Windows 11, runtime 158). Almost all of that was inside WebView2: reading the body took 3–15 ms and building
  the response 2 ms. So the page posts `__send`, gets a buffer from `CreateSharedBuffer` + `PostSharedBufferToScript`,
  fills it and posts `__filled`; the result comes in a buffer of its own, with the reply's headers in its
  `additionalData`. The call becomes the same `WebView::Request` as a fetched one (`take_call`), so `Api` doesn't
  know the difference. The page keeps a binary result's buffer as its `ArrayBuffer`, with no copy. It's posted
  read-write: a page writing to a read-only buffer crashes the renderer. A runtime without `ICoreWebView2_17` uses
  `fetch`.

Small JSON is posted. Bytes and JSON from 64 KB on (`LARGE_CALL`) take the page's other way. Measured on macOS: a
small call took 63 µs posted and 110 µs fetched; 6.5 MB of JSON took 84 / 45 ms up and 36 / 33 ms down; 10 MB of
bytes took 87 / 2 ms up and 36 / 2 ms down (posted as base64). A posted call whose result is binary or large gets a
number back. The result waits in `Api::Stash` until the page fetches it with `__result` (one more round trip), and
is dropped after a minute if the page never does. On Windows, one `ExecuteScript` with 6.5 MB of JSON took 320 ms,
which is why large JSON results go this way too. Pages from elsewhere (`RADBAS_VIEW_DEV_URL`) post
everything, bytes as base64. On Windows a dev URL page still uses shared buffers. There are no `Blob`
payloads: WKWebView drops `Blob` bodies of custom scheme requests, so the page passes `await blob.arrayBuffer()`.

Replies to posted calls, `publish` and `Call#emit` go through one `Api::Outbox`. They go out as one `eval` per
loop iteration, in order, each in its own `try`, so a throwing `__message` subscriber doesn't drop the rest (its
error is rethrown from a `setTimeout`). This made 10,000 publishes from one handler take 28 instead of 61 ms on
macOS, and a sync handler's own `publish` now arrives before its reply. Values from 1 KB on go as `JSON.parse('...')`
(`Api.js_value`), because the web view parses a large object literal as source code: 6.5 MB of JSON back took 42
instead of 830 ms. Below 1 KB, the literal is slightly faster.

Fetched and shared-buffer replies aren't ordered with those `eval`s. Each batch therefore ends with `__batch(n)`. A
reply names the newest batch if one opened after its call came in or was open then (`Outbox#mark`, `#since`,
header `X-Radbas-Batch`), and the page waits until it has seen that batch. Older batches are never named, since
they may have gone to a page that reloaded since. So a handler's messages arrive before its result on every way.

The page's call ids start at a random offset below 2^40. A reply still on its way from before a reload (F5, a Vite
full reload, WebView2's renderer reload) then can't settle a call of the new page. Cancelling needs nothing per
platform: an abort rejects in the page at once and posts `{ cancel: id }`, which sets `Call#cancelled?`. The
`fetch` itself isn't aborted; its response is ignored.

Typed handlers (`handle(name, type) { |value, call| }`) parse the payload straight into the type, with no
`JSON::Any` tree in between, and `Bytes` pass through both ways. The `Call` parameter is optional: a captured
block may declare fewer parameters than its type restriction, so one `handle` covers both.

Benchmarks (`crystal run --release spec/manual/bridge_bench.cr`, best of 5 in ms, setup excluded). They are from
different machines, so compare within a column:

| case                          | macOS (arm64) | Windows 11 (runtime 158) | Linux (x86_64, WebKitGTK 2.54, Wayland) |
| ----------------------------- | ------------: | -----------------------: | --------------------------------------: |
| 10k sync calls, sequential    | 644 (610–750) |                    2,405 |                                   1,226 |
| 10k async calls, concurrent   |           112 |                      327 |                                     133 |
| 6.5 MB JSON to / from Crystal |       43 / 39 |                146 / 110 |                                 90 / 106 |
| 10 MB bytes to / from Crystal |         2 / 3 |                    9 / 6 |                                 11 / 28 |
| 10k publishes from one call   |            22 |                       76 |                                      69 |

Crystal's own parse / generate of the 6.5 MB `Array(Row)` is about 90 / 55 ms of the JSON times on Windows and Linux.

## Not in it, on purpose

These are left out until an app needs them, not forgotten. Each is a feature of its own with platform code on all
three sides, and the first apps don't need it:

- More than one window. `App` has one `WebView` and one `NativeWindow`; the web view's custom scheme and
  `WebView.instance` on macOS assume one per process.
- Tray icons, notifications, a single instance (a second start focusing the first), file associations and
  "open with", deep links.
- Installers and signing: a WebView2 Runtime bootstrapper, macOS notarization, AppImage / Flatpak. `bin/radbas-view
  build` stops at the binary (and the ad-hoc signed bundle on macOS).

## Linux

- Responses on the `radbas:` scheme carry `Content-Type` as a header field too.
  `webkit_uri_scheme_response_set_content_type` only sets the MIME type, and `fetch` sees the header fields alone,
  so without it the bridge read every result as JSON.
- WebKitGTK 2.40 is the minimum: `webkit_web_view_evaluate_javascript` and
  `webkit_uri_scheme_request_get_http_body` are from 2.40, and both are linked directly.
- WebKit 2.42 and later shows a blank page with its DMA-BUF renderer on X11 with the NVIDIA driver. The workaround
  checks only the GDK display type (`GdkX11Display`) and `/sys/module/nvidia`, not upstream's environment
  heuristics (`WAYLAND_DISPLAY`, `XDG_SESSION_TYPE`, ...). What matters is the backend GDK actually uses, which also
  covers `GDK_BACKEND=x11` inside a Wayland session.
- GTK only reports the current geometry, so `NativeWindow` tracks the last one the window had on its own
  (`size-allocate`, and `configure-event` for moves on X11, while it isn't maximized, fullscreen or tiled).
  `placement` saves that one, so quitting while maximized doesn't make the maximized size the normal one.
  Wayland ignores the position, and Mutter places the window. On X11, a window started maximized unmaximizes to
  the work area's top left: Mutter ignores the position of a window mapped maximized, and showing it unmaximized
  first would be the flash `show_when_ready` avoids.
- `NativeWindow#frameless!` only does the hide / unrealize dance on a window that's already shown. `App` calls it
  before `show`, so normally it doesn't.

## macOS

- The launch is the simple one: `WebView.new` sets the app delegate and, for a plain binary, the activation policy,
  then calls `[NSApp finishLaunching]`. `show` activates a plain binary. There's no "run until launched" and no
  `applicationDidFinishLaunching:`. Both a plain binary and a bundle come to the front, the page has key focus and
  the menu works with it.
- The delegate classes (`RadbasAppDelegate`, `RadbasWindowDelegate`) live in `web_view/cocoa.cr`.
  `applicationShouldTerminate:` always answers `NSTerminateCancel` and quits through `terminate`, because otherwise
  AppKit calls `exit()` before the teardown. This also cancels a logout. Protocols are only added when the runtime
  has them: `objc_getProtocol` returns nil for `WKScriptMessageHandler`, and WebKit doesn't check.
- `ObjC.send` calls `objc_msgSend` through a proc, which gets no C ABI struct lowering. `NSSize` and `NSPoint` go as
  two `Float64`, which matches the C ABI on arm64 and x86_64. Calls that pass or return an `NSRect` use typed lib
  funs that are linker aliases of `objc_msgSend` (`-Wl,-alias,...` in `platform/cocoa.cr`), because Crystal allows
  one declaration per C symbol. On x86_64 the rect getter aliases `objc_msgSend_stret`.
- `frameless!` keeps the content size, so the page keeps the size `size=` gave it and the window loses the title
  bar's height. `size=` centers the hidden window, and `placement=` then moves it.
- `maximize` / `restore` don't use `zoom:`. Its animation is a blocking loop in which the web content process
  can't deliver frames, so the page got one `resize` at the end and the window grew around the old frame. They
  animate `setFrame:display:` through the window's `animator` instead (the page gets a `resize` every frame) and
  remember the frame before maximizing. Without one (started maximized), `restore` goes to 3/4 of the screen,
  centered. AppKit's own zoom (Option + green button, double click on a native title bar) is redirected there
  through `windowShouldZoom:toFrame:` → `WebView#on_zoom`, so both agree on the frame to go back to.
- `state_dir` is unused: WKWebView keeps its data in `~/Library/WebKit`. The wake source is invalidated in `destroy`
  but not released, because a late `wake` from a worker may still signal it.

## Windows

- The loader is ported from upstream's `loader.hh` (`web_view/win32_loader.cr`). It looks up the stable runtime in
  the registry (HKLM, then HKCU, 32-bit view), loads `EBWebView\<arch>\EmbeddedBrowserWebView.dll` and calls
  `CreateWebViewEnvironmentWithOptionsInternal`. `WebView2LoaderStatic.lib` links and works, but it's 11 MB per
  architecture, too much to vendor, and fetching it at install time wasn't wanted. If Microsoft changes the
  internal export, a `WebView2Loader.dll` in the exe's folder is used instead (`LOAD_LIBRARY_SEARCH_APPLICATION_DIR`,
  not PATH).
- Creating the environment or the controller isn't retried (upstream retries 60 × 200 ms). A failure raises
  `WebView::Error` with the HRESULT, and `ERROR_INVALID_STATE` gets a hint about the shared user data folder.
- The profile goes to `AppDirs.state(id) / "WebView2"` under `%LOCALAPPDATA%`, not upstream's `%APPDATA%\<exe>`:
  caches don't belong in the roaming profile.
- The page comes from `https://radbas.localhost/` through `WebResourceRequested`, with `Cache-Control: no-store`,
  because WebView2 may cache intercepted responses. A custom scheme would need `ICoreWebView2EnvironmentOptions4`
  and scheme registration objects.
- The top-level window hosts the controller directly, with no host child window like upstream's. A message-only
  window's `WM_APP` runs `drain`. `WebView`'s window proc handles `WM_CLOSE`. `NativeWindow#initialize` installs a
  subclass for the window chrome (the frameless frame, the sizing cursor).
- COM handlers are one generic `Com.callback(iid) { |a, b| }` (IUnknown + `Invoke(a, b)`), allocated with
  `GC.malloc` and kept in a class-level set until the last `Release`, because Crystal binds no
  `GC_malloc_uncollectable`. `put_Bounds(RECT)` passes the 16-byte struct as a pointer on x64 and as two registers
  on arm64, since procs don't get C ABI struct lowering.
- DPI awareness is `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)`, linked directly with no fallbacks
  (Windows 10 1703; the runtime needs 10 anyway). `WM_DPICHANGED` applies the suggested rect. `placement=` calls
  `SetWindowPlacement` twice, so a placement on a monitor with another DPI isn't scaled a second time.
- `size=` / `min_size=` are CSS pixels, scaled by the window's DPI, plus the measured frame (window minus client
  rect, so frameless counts). The frame is measured only in the restored state (`WM_SIZE` `SIZE_RESTORED`, `size=`,
  `min_size=`), never in `WM_GETMINMAXINFO`: during a restore from maximized that one arrives with the maximized
  frame and made the window 12 px taller each time. `frameless!` on the hidden window shrinks it by the caption, so
  the page keeps its size.
- `placement=` on the hidden window uses `SW_HIDE` and sets `show_maximized`, so the window first appears in
  `show`, already placed and maximized.
- The dark caption (`DWMWA_USE_IMMERSIVE_DARK_MODE`) follows the app color's luminance, not the system theme: on
  Windows 11 the caption has the app color anyway.
- `add_ProcessFailed` goes to `process_gone` (see [Crashes](#crashes)): a browser process exit with the browser
  gone, a main frame renderer exit with the page gone, other kinds are only logged. The RivaTuner Statistics Server
  overlay (`RTSSHooks64.dll`, MSI Afterburner) injects into `msedgewebview2.exe` and crashed the browser process,
  which left the frameless window empty with no way to close it. Slots and IIDs are checked against `WebView2.h`
  of SDK 1.0.4314.35.
