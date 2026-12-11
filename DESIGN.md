# Design

How the shard is built and why. For using it, see the [guide](guide/README.md).

radbas Desktop talks to the platform's own web view directly: WebKitGTK on Linux, WKWebView on macOS, WebView2 on
Windows. There is no C or C++ library in between. It started out on the `webview` shard (naqvis/webview over the C++
webview/webview 0.12), which was replaced by its own layer. [webview/webview](https://github.com/webview/webview)
(commit `f244320`, `core/include/webview/detail/`) was the reference for the platform calls; files ported closely from
it keep a credit line.

## Layout

The repo has three parts: the `radbas-desktop` shard (`src/`), the `@radbas/desktop` npm package for the page
(`js/`) and the starter app, which is also the test app (`template/`). The shard and the package always share one
version.

`src/radbas-desktop/` is split into layers. Each layer only uses the ones above it. A layer's files sit in its own
folder; `app.cr`, `event_loop.cr`, `web_view.cr` and `native_window.cr` stay at the top as the entry of theirs, next
to a folder of the same name with the rest:

| Layer    | Files                                           | What                                                                                     |
| -------- | ----------------------------------------------- | ---------------------------------------------------------------------------------------- |
| platform | `platform/*.cr`                                 | C bindings (GTK, WebKitGTK, AppKit / ObjC, Win32, COM, WebView2) and the FFI helpers they need (`ObjC.send`, `Com.callback`), no app logic |
| web view | `event_loop.cr`, `event_loop/*.cr`, `web_view.cr`, `web_view/*.cr` | `EventLoop`, one per process: the toolkit, the event loop, dispatch, the UI thread (`event_loop/ui_thread.cr`), what all windows share. `WebView`, one per window: creates the window and the browser, serves the page, takes calls, bridge script, close requests from the OS |
| window   | `native_window.cr`, `native_window/*.cr`        | window chrome on `WebView#window`: frameless, drag / resize, placement; never the browser |
| bridge   | `bridge/*.cr`                                   | `Api`, `ApiRouter`, `Call`, `ApiError`, `HandlerMode`: calls, replies, `publish` and typed handlers on one `WebView`; the router and worker threads all windows share |
| app      | `app.cr`, `app/*.cr`, `app/handler/*.cr`        | puts it together: `Window` (a `WebView`, its `NativeWindow` and `Api`), `App` (the windows, `App#run`), `ClosePrompt`, `Plugin`, the app's info, dirs, log and page, the built-in handlers |
| plugins  | `plugins/*.cr`, `plugins/*/*.cr`                | opt-in features on top of the app layer, only through its public API, see [Plugins](#plugins) |

Ownership follows from who creates what. `EventLoop` initializes the toolkit and runs the loop, so it owns what is
there once per process: dispatch, the app's quit and reopen events (macOS), the custom scheme (Linux), the WebView2
environment and the message-only window (Windows). `WebView` creates one native window and the browser in it, so it
owns everything that comes from them: the OS close event, the browser's background and zoom, the page and the calls.
`NativeWindow` only gets `WebView#window` (a `GtkWindow*`, `NSWindow*` or `HWND`) and adds the chrome around the
browser. It never touches the browser itself. `Api` sits on `WebView`'s message and request callbacks and doesn't
know about the window. It hands the `Window` it belongs to to every `Call` (`Call#window`), the one place the bridge
holds something of the app layer, and never calls it. The built-in handlers take the window from the call.

The platform split is the same in both middle layers. `event_loop.cr`, `web_view.cr` and `native_window.cr` hold
the shared part and, in their header comment, the list of what a platform file implements. Below them is one file per platform
(`gtk.cr`, `cocoa.cr`, `win32.cr`), picked at compile time by `flag?`. Shared code calls platform code only through
that list. Platform code calls back into a few protected methods (`drain`, `receive`, `answer`, `stopped`,
`close_requested`, `closed`, `focused`). The rules that must be the same everywhere live in those shared methods: which origin may talk
to Crystal, what a request for a file gets, when a call is complete. A backend only does the native plumbing.

`platform/` holds bindings and the FFI helpers that make them usable (calling through a vtable or `objc_msgSend`, a
COM object made in Crystal), but no decisions, so both middle layers can use it without reaching into each other's
folders.
One exception stays on purpose. On Linux, the rounded corners of a frameless window override WebKitWebView's class
`draw` handler to clip it. That's window chrome that needs the web view's class, not the instance, so it lives in
`NativeWindow`.

## Plugins

A plugin is an opt-in feature in three parts: a Crystal module with the feature itself (`Dialog.open`,
`Shell.open_url`), usable without a page; a handler (`Dialog::Handler`, a `Plugin`) that only adapts it to the
bridge (payload types, the mode, `ApiError`); and a wrapper in `@radbas/desktop/<name>`. Its files follow the platform
split of the middle layers: `plugins/<name>.cr` holds the shared part and requires `<name>/handler.cr` and one of
`<name>/gtk.cr`, `cocoa.cr`, `win32.cr` next to it. An app requires `radbas-desktop/plugins/<name>`.

Nothing requires a plugin but the app, so its bindings (`platform/file_dialogs.cr` and `platform/gtk_file_dialogs.cr`
for the dialogs, `platform/gtk_shell.cr` for the shell) and anything they link are only compiled in when it's used. The
root `@radbas/desktop` doesn't import the plugins either: `installDefaults` takes `openUrl` as an option instead of
importing the shell plugin.

The shipped plugins use only the app layer's public API (`App#handle`, `App#use`, `Window#native_handle`), not the
protected methods the `Radbas::Desktop` namespace could reach. An app's own plugin is written the same way, so they show
what one can do. `dialog` and `shell` were built-in handlers before; they moved out so an app exposes to its page only
what it asked for.

## The three web views

|                        | Linux                                     | macOS                                          | Windows                                         |
| ---------------------- | ----------------------------------------- | ---------------------------------------------- | ----------------------------------------------- |
| window / browser       | `GtkWindow` / `WebKitWebView`             | `NSWindow` / `WKWebView`                       | `HWND` / `ICoreWebView2Controller`              |
| event loop             | `g_main_loop_run`                         | `[NSApp run]`                                  | `GetMessageW` loop                              |
| once per process       | the `radbas` scheme on WebKit's default context | app delegate, wake source              | COM, DPI awareness, window classes, message-only window, WebView2 environment |
| callbacks find the view | signal data, the request's web view      | `WebView.find(window / web view / controller)` | window data (`GWLP_USERDATA`)                   |
| page origin            | `radbas://app/` (custom scheme)           | `radbas://app/` (`WKURLSchemeHandler`)         | `https://radbas.localhost/` (`WebResourceRequested`) |
| page posts with        | `webkit.messageHandlers.radbas`           | `webkit.messageHandlers.radbas`                | `chrome.webview.postMessage`                    |
| large and binary calls | `fetch` to the scheme                     | `fetch` to the scheme                          | shared buffers (`ICoreWebView2_17`), else `fetch` |
| `wake` (any thread)    | `g_idle_add_full`                         | `CFRunLoopSource` in the common modes          | `WM_APP` to a message-only window               |
| OS close event         | `delete-event`                            | `windowShouldClose:` (quit: `applicationShouldTerminate:`) | `WM_CLOSE`                          |
| window gone            | `destroy`                                 | `windowWillClose:`                             | `WM_DESTROY`                                    |
| owner                  | `gtk_window_set_transient_for`            | `addChildWindow:ordered:` in `show`            | owner `HWND` in `CreateWindowExW`               |
| profile                | WebKit's default, under `$XDG_DATA_HOME` / `$XDG_CACHE_HOME` | `~/Library/WebKit/<bundle id or binary>` | `<state dir>\WebView2`                      |

## Threads

All UI work happens on the main thread, the UI thread. AppKit only works there, so `event_loop/ui_thread.cr` records the
thread while it loads, before any of the app's code runs, and `App#run` raises anywhere else. The event loop
runs on the main fiber with native frames on its stack (`EventLoop#run` → C → callback). If Crystal's monitor
detached the scheduler during a blocking syscall, that fiber would resume on another thread and the toolkit would
crash. So the `Fiber.syscall` override in `event_loop/ui_thread.cr` lets the UI thread simply block. That costs nothing,
since it doesn't run other fibers while inside the event loop anyway.

Other threads reach the UI thread through `EventLoop#dispatch` (`WebView#dispatch` and `App#dispatch` call it). It
pushes a proc onto the `DispatchQueue`. The first
push after a `drain` calls the platform's `wake`, and the UI thread then runs everything queued in one `drain`.
Async handlers run on a `Fiber::ExecutionContext::Parallel` (`workers:` threads). Plain `spawn` doesn't run while
the window is open, which is why `show_when_ready`'s timeout and the app's background work use their own
execution contexts.

Every call is dispatched, sync ones too. The message callback only parses the message and queues the call.
Handlers that run modal loops (dialogs, `win.drag`, `win.resize`) would otherwise run them inside the web view's
callback. WebView2 warns about that reentrancy, and every handler author would have to know which calls are
affected. That costs one loop iteration per call (1,000 sequential calls took ~70 ms either way on macOS).

A dialog runs a nested event loop, and calls and `publish` keep arriving during it. A second file dialog would
stack on top of the first, so `Dialog` refuses it (`Dialog::AlreadyOpen`, an `ApiError` in the page), in any window:
the dialogs are app modal on macOS and Linux, and on Windows a second window's dialog loop would run inside the
first's, which can't return before it. macOS needs
the run loop source in the common modes for this: main-queue blocks (`dispatch_async_f`, used at first) don't nest,
so every call and `publish` waited until the dialog closed.

## Startup and quitting

`App#run` starts the `EventLoop`, installs the menu (once, macOS) and opens the main window. `App#open_window`
creates a `WebView` hidden and sets everything up before the first frame: size, zoom, background, frameless style,
fixed size, on top, min size, icon, centered, restored placement. The min size comes after the frame changes, which
Windows measures it with, and a fixed-size window's min size is its size. Centering comes after the frame changes
too, which change the window's size: on the display of the owner, else of the focused window, so a window opened
from one on a second display opens there; the OS alone would put it on the primary one (Windows) or the main screen
(macOS). Placement comes last and wins: a fixed-size window only gets its position back. Then it runs the hooks, loads the page and calls `show_when_ready`. The bridge posts
`WebView::READY` once the page's `load` event fired and `document.fonts.ready` resolved, and `receive` shows the
window then. If the page never loads, the window is shown after `App::SHOW_TIMEOUT` (3 s) anyway. Showing it right
after `load` gave an empty frame in the app color until the page's scripts had run. Waiting for the first paint isn't
possible, because a hidden web view doesn't paint on any platform (`requestAnimationFrame` doesn't run). Debug logs
give the startup times since `App#run`.

Every way to close a window runs the same path. The OS close event (see the table) goes to
`WebView#close_requested`, which calls `on_close_request`: `Window#close_now`, or the `ClosePrompt` with
`confirm_close`. `close_now` closes the windows it owns, saves the placement while the window still exists, closes
the `Api` (nothing reaches the view any more: async results and `publish` are dropped) and calls `WebView#close`.
That destroys the native window, and the platform's "window gone" event (see the table) calls `WebView#closed`:
it lets go of every call not answered yet (`drop_requests`) and of the native objects, and calls `on_closed`, where
`App` forgets the window. The same `closed` runs when the OS destroys a window on its own (without an
`on_close_request`), so `App` never keeps a window that's gone. When the last one is gone, `App` ends the loop,
unless `on_all_closed` keeps the app running.

Quitting (Cmd+Q, Dock "Quit", `App#quit`) asks every window to close, the way its close button does; the app ends
once the last one closed. A page that keeps its window open stops the quit. After `run` returns, the windows still
open are closed the same way and `EventLoop#destroy` runs what's still dispatched and lets go of the toolkit.

## Crashes

A web view runs the page in a process of its own, which can crash or be killed (out of memory, a driver, an
injected overlay). Every backend reports it to `WebView#process_gone` (WebKitGTK: `web-process-terminated`,
WKWebView: `webViewWebContentProcessDidTerminate:`, WebView2: `ProcessFailed`), and the shared code decides: the
page is reloaded once; a second crash within 10 s, or a browser that's gone altogether (WebView2's browser
process), goes to `on_crash`. `App` logs it, shows an error dialog (one at a time: WebView2's browser process takes
every window with it) and closes that window the normal way, so the placement is saved; the others stay. Without
that, the window stayed empty, and a frameless one couldn't even be closed.

## The page

`Radbas::Desktop.embed_page` runs `app/page_files.cr` at compile time. It reads every file of the built page and prints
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

Debug builds (`DEBUG`, decided at compile time) load the page from `RADBAS_DESKTOP_DEV_URL` if it's set. The Vite dev
server then runs in the app's window with the real handlers and hot reload, and its origin is the one allowed to
talk. Release builds ignore it, even with `debug: true`.

The Vite plugin leaves the build alone. Vite builds from `index.html` and writes its own `/assets/...` tags with
`crossorigin`, and these work under the app's origin. The plugin only adds the CSP `<meta>`, after `<meta charset>`
(or right after `<head>`). `connect-src` always keeps `'self'`, because large calls are `fetch` requests to the
page's own origin.

## The bridge

The wire format is in the reference under [Wire format](guide/reference/wire-format.md). This section covers why it looks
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
which is why large JSON results go this way too. Pages from elsewhere (`RADBAS_DESKTOP_DEV_URL`) post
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

## Windows

`App` keeps the open windows by label. The label names the placement file too (`window` for `main`, as before there
were more, `window-<label>` otherwise), which is why it is limited to letters, digits, `_` and `-`. Opening an open
label focuses it, as Tauri does, so a page can open "the settings window" without tracking whether it is open.
Every window loads the same embedded page, at the path it was opened with: a hash route or another page of a Vite
multi-page build. There is one `ApiRouter` and one worker context for all of them, and one `Api` (outbox, stash,
calls) per window, so a window's replies and messages are ordered among themselves and closing one doesn't touch
another. `App#publish` reads the windows under a lock, so it can run on a worker thread and its messages still
arrive before the handler's result.

Native callbacks find their view on every platform without a global "the view": GTK gets it as signal data, and the
`radbas` scheme, registered once on WebKit's default context, routes each request by its web view; on macOS every
delegate and handler looks it up with `WebView.find` by the window, web view or content controller it gets; Win32
keeps it in the window's data. `WebView#track` also keeps each view alive until its window is gone, which the
pointers handed to C relied on before without anything holding them.

A few things were per process while there was one window, and broke with a second one:

- GTK's rounded corners override WebKitWebView's class `draw` handler. It's installed once, and clips only web views
  whose toplevel a frameless window marked (`g_object_set_data`).
- Windows took the background brush from the window class, which all windows share: the last `background=` colored
  every window. Each window now fills `WM_ERASEBKGND` with its own brush and frees it in `WM_NCDESTROY`.
- The sizing cursor hook (Windows) was released by any window's `WM_NCDESTROY`, also while another window was in its
  move/size loop. Only that window releases it now.
- The macOS menu bar was set per window. `EventLoop#install_menu` runs once; Close and Minimize go to the key
  window anyway.

Owner windows map to what each platform has: transient windows on Linux, child windows on macOS (added in `show`:
`addChildWindow:ordered:` shows a hidden window), owned windows on Windows (`hWndParent`, which also minimizes them
with the owner). Closing an owner closes its windows first, without asking their pages: the owner's page already
agreed, and Windows destroys owned windows with their owner anyway. Modal windows (input to the owner blocked until
the child closes) are left out, see below.

## Not in it, on purpose

These are left out until an app needs them, not forgotten. Each is a feature of its own with platform code on all
three sides, and the first apps don't need it:

- Modal windows: a window that blocks its owner until it closes. Each platform does it differently (sheets or
  `runModalForWindow:`, disabling the owner `HWND`, `gtk_window_set_modal`) and the page's calls would have to keep
  working in a nested loop. Owner windows and the page deciding what to show cover the first apps.
- Tray icons, notifications, a single instance (a second start focusing the first), file associations and
  "open with", deep links.
- Installers and signing: a WebView2 Runtime bootstrapper, macOS notarization, AppImage / Flatpak. `bin/radbas-desktop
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
- `fixed_size!` is `gtk_window_set_resizable(FALSE)`, which sizes the window to its size request: `App` sets the min
  size to the size. `on_top!` is `gtk_window_set_keep_above`, a hint X11 window managers follow. Wayland has no
  protocol for it, and GNOME ignores it.
- A custom scheme can be registered only once per `WebKitWebContext`, and every web view uses the default one, so
  `EventLoop` registers it and `WebView.scheme_request` finds the view with `webkit_uri_scheme_request_get_web_view`.
  A request from a view that's closed already gets a 410.

## macOS

- The launch is the simple one: `EventLoop.new` sets the app delegate and, for a plain binary, the activation policy,
  then calls `[NSApp finishLaunching]`. `show` activates a plain binary. There's no "run until launched" and no
  `applicationDidFinishLaunching:`. Both a plain binary and a bundle come to the front, the page has key focus and
  the menu works with it.
- The app delegate (`RadbasAppDelegate`) lives in `event_loop/cocoa.cr`, the window delegate and the WebKit handlers
  in `web_view/cocoa.cr`. A Dock click with no window open (`applicationShouldHandleReopen:hasVisibleWindows:`) goes
  to `EventLoop#on_reopen`, which opens `main` again when `on_all_closed` kept the app running.
- `windowWillClose:` arrives while AppKit is still closing the window, so `WebView#release` only stops the callbacks
  from finding the view and releases the objects on the next loop iteration.
- `applicationShouldTerminate:` always answers `NSTerminateCancel` and asks the windows to close instead
  (`EventLoop#on_quit_request`, `App#quit`), because otherwise AppKit calls `exit()` before the teardown. This also cancels a logout. Protocols are only added when the runtime
  has them: `objc_getProtocol` returns nil for `WKScriptMessageHandler`, and WebKit doesn't check.
- The web view is `RadbasWebView`, a WKWebView subclass that only overrides `acceptsFirstMouse:`. WKWebView answers
  NO there except over selected text, so the click that makes a window key never reached the page and a
  `data-window-drag` handle needed a second press. With `first_mouse` (the default) it answers YES, like the
  other platforms behave; otherwise it calls WKWebView's own method through `ObjC.send_super`
  (`objc_msgSendSuper`). The flag is on `WebView`, `NativeWindow#first_mouse=` sets it after the view exists.
- `ObjC.send` calls `objc_msgSend` through a proc, which gets no C ABI struct lowering. `NSSize` and `NSPoint` go as
  two `Float64`, which matches the C ABI on arm64 and x86_64. Calls that pass or return an `NSRect` use typed lib
  funs that are linker aliases of `objc_msgSend` (`-Wl,-alias,...` in `platform/cocoa.cr`), because Crystal allows
  one declaration per C symbol. On x86_64 the rect getter aliases `objc_msgSend_stret`.
- `frameless!` keeps the content size, so the page keeps the size `size=` gave it and the window loses the title
  bar's height. `center_on` sets the top left corner on the screen of the `near` window (`screen`), not with
  `center`, which always takes the main screen.
- A frameless window keeps the traffic lights for its native resizing. A frameless window that's also fixed-size
  hides them (`standardWindowButton:` → `setHidden:`), so it has no native buttons, like on the other platforms.
  `frameless!` and `fixed_size!` both check, so either order works. `isZoomed` is true for any window without the
  resizable style, so `maximized?` is false for a fixed-size window. `on_top!` uses `NSFloatingWindowLevel`, which a
  plain `NSWindow` keeps while the app is inactive (only panels hide on deactivate).
- `maximize` / `restore` don't use `zoom:`. Its animation is a blocking loop in which the web content process
  can't deliver frames, so the page got one `resize` at the end and the window grew around the old frame. They
  animate `setFrame:display:` through the window's `animator` instead (the page gets a `resize` every frame) and
  remember the frame before maximizing. Without one (started maximized), `restore` goes to 3/4 of the screen,
  centered. AppKit's own zoom (Option + green button, double click on a native title bar) is redirected there
  through `windowShouldZoom:toFrame:` → `WebView#on_zoom`, so both agree on the frame to go back to.
- `state_dir` is unused: WKWebView keeps its data in `~/Library/WebKit`. The wake source is invalidated in
  `EventLoop#destroy` but not released, because a late `wake` from a worker may still signal it.

## Windows

- The loader is ported from upstream's `loader.hh` (`web_view/win32_loader.cr`). It looks up the stable runtime in
  the registry (HKLM, then HKCU, 32-bit view), loads `EBWebView\<arch>\EmbeddedBrowserWebView.dll` and calls
  `CreateWebViewEnvironmentWithOptionsInternal`. `WebView2LoaderStatic.lib` links and works, but it's 11 MB per
  architecture, too much to vendor, and fetching it at install time wasn't wanted. If Microsoft changes the
  internal export, a `WebView2Loader.dll` in the exe's folder is used instead (`LOAD_LIBRARY_SEARCH_APPLICATION_DIR`,
  not PATH).
- There is one environment for all windows (`EventLoop#environment`, created with the first one), so they share a
  browser process; each window creates only its controller. Creating either pumps messages until WebView2 is done
  (`EventLoop#pump_until`), like a dialog's loop. A `WM_QUIT` in there fails the window and is posted again, so the
  app still quits.
- Creating the environment or the controller isn't retried (upstream retries 60 × 200 ms). A failure raises
  `WebView::Error` with the HRESULT, and `ERROR_INVALID_STATE` gets a hint about the shared user data folder.
- The profile goes to `AppDirs.state(id) / "WebView2"` under `%LOCALAPPDATA%`, not upstream's `%APPDATA%\<exe>`:
  caches don't belong in the roaming profile.
- The page comes from `https://radbas.localhost/` through `WebResourceRequested`, with `Cache-Control: no-store`,
  because WebView2 may cache intercepted responses. A custom scheme would need `ICoreWebView2EnvironmentOptions4`
  and scheme registration objects.
- The top-level window hosts the controller directly, with no host child window like upstream's. The event loop's
  message-only window's `WM_APP` runs `drain`. `WebView`'s window proc handles `WM_CLOSE` and `WM_DESTROY`. `NativeWindow#initialize` installs a
  subclass for the window chrome (the frameless frame, the sizing cursor).
- COM handlers are one generic `Com.callback(iid) { |a, b| }` (IUnknown + `Invoke(a, b)`), allocated with
  `GC.malloc` and kept in a class-level set until the last `Release`, because Crystal binds no
  `GC_malloc_uncollectable`. `put_Bounds(RECT)` passes the 16-byte struct as a pointer on x64 and as two registers
  on arm64, since procs don't get C ABI struct lowering.
- DPI awareness is `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)`, linked directly with no fallbacks
  (Windows 10 1703; the runtime needs 10 anyway). `WM_DPICHANGED` applies the suggested rect. `placement=` calls
  `SetWindowPlacement` twice, so a placement on a monitor with another DPI isn't scaled a second time. `center_on`
  moves the window onto the other monitor first, and if `WM_DPICHANGED` changed its DPI, sets the page's size again
  at the new one.
- `size=` / `min_size=` are CSS pixels, scaled by the window's DPI, plus the measured frame (window minus client
  rect, so frameless counts). The frame is measured only in the restored state (`WM_SIZE` `SIZE_RESTORED`, `size=`,
  `min_size=`), never in `WM_GETMINMAXINFO`: during a restore from maximized that one arrives with the maximized
  frame and made the window 12 px taller each time. `frameless!` and `fixed_size!` change the frame of the hidden
  window, and `frame_changed` then fits the window around it, so the page keeps its size.
- `fixed_size!` removes `WS_THICKFRAME` and `WS_MAXIMIZEBOX`: no sizing border, snapping or Win+Up. Frameless, the
  remaining thin border keeps the DWM shadow, and the top edge has no resize hit test. Its `placement=` takes only
  the saved position and calls `SetWindowPlacement` once, so `WM_DPICHANGED` scales the window on a monitor with
  another DPI and the page keeps its size. `on_top!` is `HWND_TOPMOST`.
- `placement=` on the hidden window uses `SW_HIDE` and sets `show_maximized`, so the window first appears in
  `show`, already placed and maximized.
- The dark caption (`DWMWA_USE_IMMERSIVE_DARK_MODE`) follows the app color's luminance, not the system theme: on
  Windows 11 the caption has the app color anyway.
- `add_ProcessFailed` goes to `process_gone` (see [Crashes](#crashes)): a browser process exit with the browser
  gone, a main frame renderer exit with the page gone, other kinds are only logged. The RivaTuner Statistics Server
  overlay (`RTSSHooks64.dll`, MSI Afterburner) injects into `msedgewebview2.exe` and crashed the browser process,
  which left the frameless window empty with no way to close it. Slots and IIDs are checked against `WebView2.h`
  of SDK 1.0.4314.35.
