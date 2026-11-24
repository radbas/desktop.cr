# Native web view: open checks and decisions

The `webview` shard (naqvis/webview, C++ webview/webview 0.12) is replaced by our own layer over WebKitGTK,
WKWebView and WebView2 (`src/radbas-view/web_view*`, layers in the README under "Layers"). All phases are done;
this file keeps what still has to be checked by hand and why things are the way they are. Delete it once the
checklist is done (the decisions are also in the code comments and the git history).

Upstream [webview/webview](https://github.com/webview/webview) (commit `f244320`, files under
`core/include/webview/detail/`) was the reference for the platform calls; files ported closely keep a credit line.

## Verification (per platform)
- `crystal spec`, `bin/ameba`, `pnpm typecheck && pnpm lint`
- `crystal run spec/manual/bridge_smoke.cr` prints `OK` and exits 0 (opens a window briefly, quits on its own
  through the `window` handler's `close`, the same quit as the close button)
- run `template/`:
  - no flash: the window appears with the page already rendered (no empty frame in the app color first), opens at
    the restored placement, frameless from the first frame
  - page from the app's origin: the smoke test prints `url`, `origin`, `secure`, `storage` (localStorage) and
    `uncaught` (should be `Error: boom`, not `Script error.`), and checks a stylesheet and a module in
    `assets/`, a dynamic import and a binary image
  - bridge: sync and async calls, a handler that raises → `ApiError` in JS, `api.publish` → `onTopic`
  - with a dialog open, calls and `publish` still arrive (e.g. an `on_start` clock); a second `dialog.open()` from
    the console while one is open → `ApiError` "a dialog is already open"
  - `window.__debug` / `window.__radbasView` set before page scripts
  - drag, edge resize, minimize / maximize / restore, `onWindowState` follows OS snapping
  - open / save dialogs
  - close button, Alt+F4 / Cmd+Q: placement saved, exit code 0
  - zoom (Ctrl + wheel, Ctrl +/-, pinch) disabled
  - dev tools in debug builds only
  - `RADBAS_VIEW_DEV_URL` with `pnpm dev`: the page loads from the dev server and calls Crystal
  - Windows: end the WebView2 browser process (`msedgewebview2.exe` without `--type=`) in Task Manager: error
    dialog, the placement saved, exit 0; end the `--type=renderer` process: the page loads again

## Not verified yet
Since the last run on each platform, close requests, the web view background and zoom moved from `NativeWindow`
into `WebView`, and every bridge call now runs from the UI queue instead of the message callback (2026-11-24, see the
log). macOS was checked again after that; Linux and Windows only compile.

- **Windows** (last run on Windows 11 before the `Bytes` page loading, the shared `load` / `serve` and the dev URL;
  everything since only cross-compiled):
  - [ ] smoke test, debug and release
  - [ ] template, debug and release, incl. the close button, Alt+F4 and `win.close()` (`WM_CLOSE` is now
    handled by `WebView`), placement round trip, background color during resize
  - [ ] `RADBAS_VIEW_DEV_URL`
  - [ ] Ctrl + wheel and pinch don't zoom
  - [ ] browser / renderer process killed (see above)
  - [ ] missing runtime (VM or renamed registry key): error dialog
  - [ ] a second monitor with another DPI
  - [ ] dialogs and keyboard by hand, calls and `publish` during a dialog, a second dialog refused
  - [ ] title bar drag and edge resize (they now start from `WM_APP` → `drain`, not inside `WebMessageReceived`)
  - [ ] arm64
- **macOS** (arm64 checked by script: specs, smoke test, dev URL, bundle and plain binary, quit Apple Event saves
  the placement):
  - [x] close button, Cmd+W, Cmd+Q by hand
  - [x] drag, maximize / restore (button, Option + green button, double click on the title bar)
  - [x] dialogs, inspector docking, no white flash
  - [ ] x86_64 (only cross-compiled, uses the `objc_msgSend_stret` alias)
- **Fetch calls** (2026-11-24, checked on macOS, see the log; Windows uses shared buffers instead): on Linux
  - [ ] `crystal run spec/manual/bridge_smoke.cr` and `-- --post` print `OK`
  - [ ] `crystal run --release spec/manual/bridge_bench.cr`: numbers into the log, bytes cases in single-digit ms
  - [ ] WebKitGTK < 2.40 (no `webkit_uri_scheme_request_get_http_body`) falls back to posting,
    `window.__radbasIpc` is false
  - [ ] a reload (F5) while a large async call runs: no crash, the new page's calls work
- **Shared buffer calls** (2026-11-24, Windows 11, runtime 158, see the log):
  - [x] smoke test (debug and release) and `-- --post` print `OK`
  - [x] benchmark: numbers in the log, bytes cases in single-digit ms
  - [ ] a reload (F5) while a large async call runs, and during an upload: no crash, the new page's calls work
  - [ ] a runtime without ICoreWebView2_17 falls back to `fetch` (fake it by skipping `enable_shared_buffers`)
- **Linux** (last run before the close request / background / zoom move):
  - [ ] smoke test, template: close button and Alt+F4 (`delete-event` is now connected by `WebView`),
    background color, touchpad pinch doesn't zoom
  - [ ] title bar drag and edge resize from a dispatched call, dialogs, calls and `publish` during a dialog
  - [ ] X11 (`GDK_BACKEND=x11`) and Wayland

## Decisions log
(append: date, platform, decision, reason)

- 2026-11-23, all: one channel instead of webview's binding per function: the page posts `{id, action, payload}`,
  Crystal answers once with `__reply(id, <json>)` (JSON as a JS literal), whenever the handler is done. Sync
  handlers run directly in the message callback, deferred ones are dispatched, async ones go to workers.
- 2026-11-23, all: `Api` checks `close` again when a dispatched reply or publish runs, not only when queuing,
  so nothing touches the view after `close` (matches the documented behaviour of deferred handlers).
- 2026-11-23, all: the window is created hidden and shown by `WebView#show` once `NativeWindow` has set the
  background, frameless style, placement and size, so the first frame is already right.
- 2026-11-23, Linux: the DMA-BUF workaround checks only the GDK display type (`GdkX11Display`) and
  `/sys/module/nvidia`, not upstream's environment heuristics for Wayland (`WAYLAND_DISPLAY`,
  `XDG_SESSION_TYPE`, `DESKTOP_SESSION`): what matters is the backend GDK actually uses, which also covers
  `GDK_BACKEND=x11` inside a Wayland session.
- 2026-11-23, Linux: `NativeWindow#frameless!` only does the hide / unrealize dance when the window is already
  shown; `App` calls it before `WebView#show`, so normally it doesn't.
- 2026-11-23, all: the page is served from the app's own origin instead of webview's `set_html`. Under `set_html`
  the page's origin is `null`, localStorage throws `SecurityError` and WebKit reports uncaught errors as
  "Script error."; served from `radbas://app/` it has a secure origin, localStorage works and errors keep their
  message. Also no 2 MB limit on WebView2.
- 2026-11-23, Windows: loader ported from upstream `loader.hh` (`web_view/win32_loader.cr`): registry lookup of the
  stable runtime (HKLM, then HKCU, 32 bit view), `EBWebView\<arch>\EmbeddedBrowserWebView.dll`,
  `CreateWebViewEnvironmentWithOptionsInternal`. `WebView2LoaderStatic.lib` (NuGet 1.0.4314.35, BSD) links and works,
  but is 11 MB per architecture (7 MB without debug info), too much to vendor, and fetching it at install time
  wasn't wanted. Escape hatch if Microsoft changes the internal export: a `WebView2Loader.dll` in the exe's folder
  (`LOAD_LIBRARY_SEARCH_APPLICATION_DIR` only, not PATH) is used instead.
- 2026-11-23, Windows: no retries on environment / controller failure (upstream retries 60 x 200 ms); a failure
  raises `WebView::Error` with the HRESULT, `ERROR_INVALID_STATE` gets a hint about the shared user data folder.
  `App#fail` no longer appends its "Is the WebView2 Runtime installed?" hint, the loader's message says so itself.
- 2026-11-23, Windows: the WebView2 profile goes to `AppDirs.state(id) / "WebView2"` (`%LOCALAPPDATA%`), not
  upstream's `%APPDATA%\<exe name>`: caches don't belong in the roaming profile.
- 2026-11-23, Windows: DPI awareness via `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)` linked directly,
  no fallbacks (needs Windows 10 1703; `GetDpiForWindow` already needed 1607, the WebView2 Runtime needs 10 anyway).
  `WM_DPICHANGED` applies the suggested rect. `NativeWindow#placement=` calls `SetWindowPlacement` twice, so a
  placement on a monitor with another DPI isn't scaled a second time by `WM_DPICHANGED`.
- 2026-11-23, Windows: `size=` / `min_size=` are CSS pixels, scaled by the window's DPI, plus the measured frame
  (window minus client rect, so frameless counts). The frame is measured only in the restored state (`WM_SIZE`
  `SIZE_RESTORED`, `size=`, `min_size=`), never in `WM_GETMINMAXINFO`: during a restore from maximized that arrives
  with the maximized frame and made the window 12 px taller each time. `frameless!` on the hidden window shrinks it by
  the caption, so the page keeps the size `size=` gave it (webview left it 1 caption taller).
- 2026-11-23, Windows: `placement=` on the hidden window uses `SW_HIDE` and tells `WebView#show` to maximize
  (`show_maximized`), so the window first appears in `show`, already placed and maximized.
- 2026-11-23, Windows: the top-level window hosts the WebView2 controller directly (no extra host child window like
  upstream), plus a message-only window whose `WM_APP` runs `drain`.
- 2026-11-23, Windows: COM handlers are one generic `Com.callback(iid) { |a, b| }` (IUnknown + `Invoke(a, b)`):
  allocated with `GC.malloc`, kept in a class-level set until the last `Release` (Crystal binds no
  `GC_malloc_uncollectable`). `put_Bounds(RECT)` passes the 16 byte struct as a pointer on x64 and as two registers on
  arm64 (procs don't get C ABI struct lowering).
- 2026-11-23, Windows: the page comes from `https://radbas.localhost/` via `WebResourceRequested`, with
  `Cache-Control: no-store` (WebView2 may cache intercepted responses). No custom scheme: that needs
  `ICoreWebView2EnvironmentOptions4` and scheme registration objects.
- 2026-11-23, Windows: dark caption (`DWMWA_USE_IMMERSIVE_DARK_MODE`) follows the app color's luminance, not the
  system theme like upstream's `theme.hh`: the caption color is the app color on Windows 11 anyway.
- 2026-11-23, Windows: verified on Windows 11 (runtime 157, 175 %, one monitor): smoke test (debug and release),
  specs, template in debug and release: first frame in the app color, frameless from the start, maximize / restore,
  placement round trip incl. maximized, first run size, close request saves the placement and exits 0.
- 2026-11-23, Windows: `add_ProcessFailed` is handled. Found while testing: the RivaTuner Statistics Server overlay
  (`RTSSHooks64.dll`, MSI Afterburner) injects into `msedgewebview2.exe` and crashed the browser process (Crashpad
  dumps in `<state>\WebView2\EBWebView\Crashpad\reports`). That left the frameless window empty, with no way to close
  it. Now a browser process exit logs the exit code, shows an error dialog and posts `WM_CLOSE` (so `quit` saves the
  placement); a main frame renderer exit reloads the page, unless the last reload was less than 10 s ago; other
  kinds are only logged. Slots and IIDs checked against WebView2.h of SDK 1.0.4314.35.
- 2026-11-23, all: `Page#files` are `Bytes`; `embed_page` runs `page_files.cr` at compile time, which prints the files as
  string literals rather than `Bytes.literal` (compiles fast, no decoding at startup) or base64. `MIME.register` for
  `.html`, `.js`, `.mjs`, `.css` is in `web_view.cr` (same types on every platform).
- 2026-11-23, all: the Vite plugin no longer touches the build options (Vite builds from `index.html` and writes its
  own tags, `/assets/...` with `crossorigin`, which work under the app's origin). The CSP `<meta>` goes after
  `<meta charset>` (or right after `<head>`).
- 2026-11-23, all: `load`, the 404 / 500 handling (`serve`) and the "loaded yet?" check for `eval` are shared in
  `web_view.cr`; backends only implement `navigate` and the native request / response plumbing.
  `receive(message, source)` drops messages from other origins on every platform: any page the web view navigates
  to can post (GTK passes the main frame's URL; frames are blocked by the CSP).
- 2026-11-23, all: debug builds (compile time, `DEBUG`) load the page from `RADBAS_VIEW_DEV_URL` if it's set, so the
  Vite dev server runs in the app's window with the real handlers and hot reload; its origin is the one allowed
  to post. Release builds ignore it, also with `debug: true`.
- 2026-11-24, macOS: launch the simple way: `WebView.new` sets the app delegate, the activation policy (plain binaries
  only) and calls `[NSApp finishLaunching]`; `show` activates a plain binary. No "run until launched" and no
  `applicationDidFinishLaunching:`. Plain binary and bundle (`open`) come to the front, the page has key focus
  (`focus` in the smoke test's `env`) and the menu works with it.
- 2026-11-24, macOS: `ObjC.send` calls objc_msgSend through a proc, which gets no C ABI struct lowering. NSSize and
  NSPoint go as two Float64 (that matches the C ABI on arm64 and x86_64). Calls passing or returning an NSRect use
  typed lib funs that are linker aliases of objc_msgSend (`-Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_...` in
  `platform/cocoa.cr`), because Crystal allows one declaration per C symbol. On x86_64 the rect getter aliases
  `objc_msgSend_stret`.
- 2026-11-24, macOS: the delegate classes (`RadbasAppDelegate`, `RadbasWindowDelegate`) live in `web_view/cocoa.cr`.
  `applicationShouldTerminate:` always answers `NSTerminateCancel` and quits through `terminate` (otherwise AppKit
  calls `exit()` before the teardown); this also cancels a logout, as before. `WKScriptMessageHandler` isn't
  registered with the runtime (`objc_getProtocol` returns nil), so protocols are only added when they exist; WebKit
  doesn't check.
- 2026-11-24, macOS: `frameless!` keeps the content size, so the page keeps the size `size=` gave it and the window
  loses the title bar's height (like Windows). `size=` centers the hidden window, `placement=` then moves it.
- 2026-11-24, macOS: `state_dir` is unused: WKWebView keeps its data (localStorage, caches) in
  `~/Library/WebKit/<bundle id or binary name>`.
- 2026-11-24, macOS: wake is `dispatch_async_f` on the main queue. A dialog from a deferred handler runs inside a
  main-queue block, so blocks dispatched meanwhile (async replies, `publish`) wait until it closes, the same as with
  the shard (README says so). If that matters later: a run loop source or `performSelectorOnMainThread:` in the
  common modes would deliver during modal loops.
- 2026-11-24, macOS: `maximize` / `restore` don't use `zoom:`. Its animation is a blocking loop in which the web
  content process can't deliver frames, so the page got one `resize` at the end and the window grew around the old
  frame (from any context, not only inside a sync handler). They animate `setFrame:display:` through the window's
  `animator` instead (the page gets a `resize` every frame, measured 15 per animation) and remember the frame before
  maximizing; without one (started maximized) `restore` goes to 3/4 of the screen, centered. AppKit's own zoom
  (Option + green button, double click on a native title bar) is redirected there through
  `windowShouldZoom:toFrame:` → `WebView#on_zoom`, so both ways agree on the frame to go back to.
- 2026-11-24, all: clear layers (README, "Layers"): C bindings in `platform/` (they were in `native_window/*_lib.cr`
  and `WebView` reached into that folder); `NativeWindow` only uses `WebView#window`. The web view's background
  (`WebView#background=`, called by `NativeWindow#background=`), `disable_zoom` and close requests moved into
  `WebView`: it creates the window, so it gets the OS close event on every platform (`delete-event`, `WM_CLOSE` in
  its own window proc, the AppKit delegates) and calls `on_close_request`, which `App` sets. Before, GTK and Windows
  hooked it in `NativeWindow` (Windows through a subclass) and macOS in `WebView`. The Win32 subclass (frameless
  frame, sizing cursor) is installed in `NativeWindow#initialize` now. The smoke test quits through the `window`
  handler's `close`. Checked on macOS (specs, smoke test, quit Apple Event on the bundle), the others cross-compile.
- 2026-11-24, Linux: `NativeWindow`'s rounded corners (frameless) still override WebKitWebView's class `draw`
  handler to clip it. That's window chrome that needs the web view's class, not the instance, so it stays there.
- 2026-11-24, all: every call is dispatched, also sync ones; the message callback only parses and queues. Reverts
  the 2026-11-23 "sync handlers run directly in the message callback": `win.drag` / `win.resize` ran a modal move
  loop inside WebView2's `WebMessageReceived` (the reentrancy WebView2 warns about), and every handler author had to
  know which calls may run modal loops. The shard dispatched every call too, and drag, resize and dialogs worked
  that way on every platform. `HandlerMode::Deferred` was the same as sync then and is gone (`:deferred` no longer
  compiles). Costs one loop iteration per call; 1000 sequential calls take ~70 ms either way on macOS (arm64).
- 2026-11-24, all: replies and `publish` go through one outbox in `Api` and out as one `eval` per loop iteration, in
  order, each in its own `try` (a throwing `__message` subscriber doesn't drop the rest, its error is rethrown from
  a `setTimeout`). Before, a sync handler's own `publish` arrived after its reply. 10,000 publishes from one handler:
  61 → 28 ms on macOS. A sync handler's reply is flushed right after it, not one loop iteration later.
- 2026-11-24, all: the page's call ids start at a random offset below 2^40, so a reply still on its way from
  before a reload (F5, Vite full reload, WebView2 renderer reload) can't settle a call of the new page.
- 2026-11-24, all: `NativeWindow` refuses a second file dialog while one is open (`DialogOpen` → `ApiError`): calls
  keep arriving during a dialog's event loop, a second one would stack on top.
- 2026-11-24, macOS: wake is a `CFRunLoopSource` in the common modes on the main run loop, no longer
  `dispatch_async_f` (supersedes the entry above). Main queue blocks don't nest, so with every call dispatched,
  everything would have waited for an open dialog. Checked with a script: a sync handler spinning the run loop in
  `NSModalPanelRunLoopMode` gets a `publish` out and the page's next call in (`dispatch_async_f`: neither), and
  `abortModal` from a call handled inside an open `NSOpenPanel` closes it. The source is invalidated in `destroy`
  but not released, a late `wake` from a worker may still signal it.
- 2026-11-24, all: `RadbasView.ui_thread` is set when `ui_thread.cr` loads (the main thread, before the app's code),
  not in `App#run`, which now raises when called elsewhere. The `Fiber.syscall` override stays: it's about Crystal's
  execution contexts, not the web view (the UI fiber has native frames on its stack and must not move threads).
- 2026-11-24, all: `spec/manual/bridge_bench.cr` measures the bridge (run it with `--release`). Baseline on macOS
  (arm64, postMessage + `eval`, best of 5): 10k sequential sync calls 612 ms, 10k concurrent async calls 116 ms,
  6.5 MB JSON to Crystal 43 ms and back 830 ms, 10 MB bytes as base64 to Crystal 131 ms and back 32 ms,
  10k publishes 21 ms, first call 265 ms after start. The sequential case varies by ~20 % between runs.
- 2026-11-24, all: replies and `publish` payloads from 1 KB on go as `JSON.parse('<json>')` (`Api.js_value`)
  instead of a JS literal: the web view parses a large object literal as source code. 6.5 MB of JSON back to the
  page: 830 → 42 ms. Below 1 KB the literal stays, it is a bit faster (10k publishes 21 ms, 25 ms with
  `JSON.parse`).
- 2026-11-24, all: calls can use `fetch` to `<origin>/__ipc/<action>` (the custom scheme on Linux and macOS,
  `WebResourceRequested` on Windows), the payload as the body, raw bytes or JSON, answered later through
  `WebView#finish` (WebKitGTK keeps a ref on the request, WKWebView retains the task, WebView2 takes a deferral).
  Measured on macOS, setup excluded: a small call 63 µs posted / 110 µs fetched (12 / 28 µs concurrent), 6.5 MB of
  JSON up 84 / 45 ms and down 36 / 33 ms, 10 MB of bytes up 87 / 2 ms and down 36 / 2 ms (posted as base64). So
  the bridge picks per call: small JSON is posted, bytes and JSON from 64 KB are fetched. A posted call's binary
  result waits in `Api::Stash` and the page fetches it (`__result`, one extra round trip), dropped after a minute
  if the page never does. Pages from elsewhere (`RADBAS_VIEW_DEV_URL`) and WebKitGTK < 2.40 (no request bodies)
  post everything, bytes as base64.
- 2026-11-24, all: fetch replies aren't ordered with the outbox `eval`s. Each batch ends with `__batch(n)`; a
  fetch reply names the newest batch if one opened after its call came in or was open then (`Outbox#mark`,
  `#since`), and the page waits for it. Older batches are never named: they may have gone to the page before a
  reload. Keeps "a handler's publishes arrive before its result" on both ways.
- 2026-11-24, all: a call is accepted from the main frame's URL, the same rule as for posted messages (macOS has
  no `Origin` header on custom scheme requests anyway): the task's `mainDocumentURL`, WebView2's `Source`,
  WebKitGTK's view URI. `answer` never completes a call itself, so every backend defers the same way. No `Blob`
  payloads: WKWebView drops `Blob` bodies of custom scheme requests, and working around it in the shared bridge
  wasn't wanted; the page passes `await blob.arrayBuffer()`.
- 2026-11-24, all: typed handlers, `handle(name, type) { |value| ... }`: the payload is parsed straight into the
  type (no `JSON::Any` tree), `Bytes` passes through both ways. `JSON::Any` handlers keep working. Posted payloads
  stay JSON text (`PullParser#read_raw`) until the handler's type parses them. The Vite plugin keeps `'self'` in
  `connect-src`, a page that can't fetch its own origin couldn't make large calls.
- 2026-11-24, all: benchmark after the change (macOS, best of 5, setup excluded, typed handlers): 10k sequential
  sync calls 709 ms (noise range 610-750), 10k concurrent async 112 ms, 6.5 MB JSON to / from Crystal 43 / 39 ms,
  10 MB bytes to / from Crystal 2 / 3 ms, 10k publishes 22 ms.
- 2026-11-24, all: per-call messages and cancellation, without anything per platform: every call has the page's id
  (in the path for `fetch`, `__ipc/<id>/<action>`), `Call#emit` goes through the outbox as `__channel(id, data)`
  (the batch wait keeps it before the result), an abort rejects in the page right away and posts `{ cancel: id }`.
  Typed handlers take the `Call` as an optional second block parameter (a captured block may declare fewer
  parameters than its restriction, so there's one `handle` for both). The `fetch` itself isn't aborted: the
  response is ignored, the same on every backend. Benchmark unchanged (10k sequential sync calls 644 ms).
- 2026-11-24, all: the window is shown when the page has loaded, not right after `load`: the bridge posts
  `WebView::READY` on the `load` event once `document.fonts.ready` resolves, `WebView#receive` takes it and shows the
  window (`show_when_ready`), with a 3 s fallback (`App::SHOW_TIMEOUT`, an isolated execution context) for a page that
  never loads. Shown right after `load`, the window showed the empty background until the page's scripts had run.
  Not first paint: a hidden web view doesn't paint on any platform (`requestAnimationFrame` doesn't run), so `load`
  is the latest point that doesn't wait forever. Debug logs give the startup times (web view created, page loading,
  window shown) since `App#run`.
- 2026-11-24, Windows: calls go through WebView2 shared buffers instead of `fetch` (`web_view/win32_shared_buffers.cr`).
  `WebResourceRequested` took 170 ms for 10 MB of bytes to Crystal and 110 ms back (Windows 11, runtime 158), almost
  all of it inside WebView2: reading the request body was 3-15 ms and building the response 2 ms. With
  `CreateSharedBuffer` + `PostSharedBufferToScript` the page posts `__send <id> <binary> <size> <action>`, gets a
  buffer for the body, fills it and posts `__filled <id>`; the result comes in a buffer of its own. The call becomes
  the same `WebView::Request` as a fetched one (`take_call`), so `Api` and the batch ordering are unchanged; the
  reply's headers go along in the buffer's `additionalData`. The page keeps a binary result's buffer as its
  `ArrayBuffer` (no copy); it's posted read-write, a page writing to a read-only one crashes the renderer. Large JSON
  results of posted calls now go through `Api::Stash` like binary ones (all platforms): on Windows the
  `ExecuteScript` with 6.5 MB of JSON took 320 ms. Benchmark (best of 5): 10k sequential sync calls 2,405 ms, 10k
  concurrent async 327 ms, 6.5 MB JSON to / from Crystal 146 / 110 ms (was 240-400 / 321; Crystal's own
  `Array(Row)` parse / generate is 90 / 55 ms of that, the same on Linux), 10 MB bytes to / from Crystal 9 / 6 ms
  (was 310-530 / 107), 10k publishes 76 ms.
