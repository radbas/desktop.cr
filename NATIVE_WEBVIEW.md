# Native web view without naqvis/webview

Branch `native-webview`. Status per phase in the checkboxes below; update them as you go, and note decisions
made along the way under "Decisions log" at the end.

## Goal
Replace the `webview` shard (naqvis/webview 0.2.6, which bundles the C++ webview/webview 0.12 in
`lib/webview/ext/webview.h`) with our own Crystal layer over WebKitGTK, WKWebView and WebView2. Reasons:

- webview creates and shows the window, so `NativeWindow` has to fix things up after the fact: the frameless
  style after `view.size` (macOS resets it there), the GTK titlebar once the window is already shown, the
  background after the first frame, and methods added to webview's private ObjC classes by name
  (`WebviewNSWindowDelegate`, `WebviewAppDelegate`)
- the bridge stacks two protocols (webview's promise per binding call plus our own `__pending` / `__settle`)
- no C++ build step (`libwebview.a`, `-lstdc++` / `-lc++`, the `ar` workaround in `bin/radbas-view`, `WEBVIEW_DLL`
  in `bin/radbas-view.bat`)
- no dependency on naqvis's update pace

The public Crystal API stays (`App`, `Api#handle` / `#publish`, `NativeWindow`, handlers, `HandlerMode`), and so
does the JS API of `@radbas/view` (`call`, `topic$`, `win`, ...). The wire format between them changes (see
"Bridge"); shard and npm package always ship the same version, and the existing version check in `api.ts`
warns on a mismatch.

## Reference: upstream webview
Use upstream [webview/webview](https://github.com/webview/webview) (master, commit `f244320`, Oct 2026, still 0.12
but split into readable files) as a reference for the platform API calls and their pitfalls, **not** as a
design to copy: the differences below are deliberate. Paths relative to `core/include/webview/detail/`:

| Phase | Upstream files |
|---|---|
| shared | `engine_base.hh` |
| Linux | `backends/gtk_webkitgtk.hh`, `platform/linux/webkitgtk/dmabuf.hh` |
| macOS | `backends/cocoa_webkit.hh`, `platform/darwin/{objc,cocoa,webkit}/*` |
| Windows | `backends/win32_edge.hh`, `platform/windows/webview2/loader.hh`, `platform/windows/{dpi,theme,iid,reg_key,version}.hh` |

MIT licensed; where code is ported closely (loader, DPI helpers), keep a credit line in the file header.

## Deliberate differences from webview
webview is a general embedding library (it can attach to a window the caller owns, supports many bindings
added and removed at runtime, and hides async creation). We own the whole app and have one window and one
channel, so:

| webview | here | why |
|---|---|---|
| creates *and shows* the window in the constructor | create hidden, `show` explicitly after `NativeWindow` set background, frameless style, icon, placement, size | removes the post-hoc fixes in `native_window/*.cr` and the white flash |
| generic `bind(name)` per function, random 32-hex-char ids from `crypto.getRandomValues`, reply via `eval("onReply(id, status, '<json as string>')")` → `JSON.parse` again | one fixed channel: page posts `{id, action, payload}` with a numeric counter id; Crystal answers `__reply(id, <json>)` with the JSON as a JS literal, once, whenever the handler is done | one protocol instead of two; no `__pending` / `__settle`; no double encoding |
| every incoming message is re-dispatched to the next loop iteration before the binding runs | sync handlers run directly in the message callback; deferred ones are dispatched; async go to workers | one less hop per call; keeps `HandlerMode` meaning exactly what it says |
| `dispatch` allocates a heap `std::function` per call and posts one OS event per call | one `Mutex`-guarded `Deque(Proc(Nil))` owned by Crystal; posting only wakes the UI loop when the queue was empty; the wakeup drains the whole queue | no GC registry of boxed procs referenced from C, fewer wakeups under `publish` bursts, order guaranteed |
| user scripts re-registered whenever a binding is added (`replace_user_script`) | the bridge script plus the app's init scripts are added once, before `load` | no runtime bind/unbind |
| page set as an HTML string (`set_html`: 2 MB limit on WebView2, opaque origin everywhere), so CSS and JS came in via a bootstrap and `fs/load_file` | `load(files)`: the page's files are served from the app's own origin (`radbas://app/` on Linux), `index.html` links them normally | no size limit, real origin (localStorage, uncaught error details, `'self'` in the CSP), and later code splitting and asset files (phase 5) |
| size via one call with hints (`NONE`/`MIN`/`MAX`/`FIXED`) | `min_size=` and `size=` | clearer, no hint juggling |
| Windows: top-level + extra host child window (needed for embedding) + message window; `GWLP_WNDPROC` swapping on teardown | top-level hosts WebView2 directly + message-only window for dispatch | one window and one background brush less (drops `fill_host_windows`) |
| Windows: user data in `%APPDATA%\<exe name>` (roaming profile) | `AppDirs.state(id) / "WebView2"` (`%LOCALAPPDATA%`) | caches don't belong in the roaming profile; same place as logs |
| Windows: default loader is a reimplementation calling the undocumented `CreateWebViewEnvironmentWithOptionsInternal` | same (ported), but Microsoft's `WebView2Loader.dll` next to the exe wins | no 11 MB static lib per architecture; see decisions log |
| GTK: run loop is a hand-rolled `while (!stop) g_main_context_iteration` | `GMainLoop` (`g_main_loop_run` / `g_main_loop_quit`) | standard API, same behaviour |
| errors mostly swallowed (HRESULTs unchecked, GTK init failure as generic error) | creation failures raise `WebView::Error` with the step and code; later failures are logged as warnings | `App#fail` can show something useful |

Kept from webview because they're right: the DMA-BUF workaround on X11 + NVIDIA (re-check if WebKitGTK still
needs it), the macOS "run until launched" pattern (unless `finishLaunching` proves enough, see phase 3),
activation only for unbundled macOS apps, the WebView2 clipboard-read permission, DPI handling on Windows,
pumping messages until the WebView2 controller exists.

## Design

### `RadbasView::WebView`
New file `src/radbas-view/web_view.cr` (shared part) plus `src/radbas-view/web_view/{gtk,cocoa,win32}.cr` with
the platform `private def`s, same pattern as `NativeWindow`. One window per process, so platform callbacks may
find the instance through a class var.

```crystal
class WebView
  class Error < Exception; end

  getter window : Void*   # GtkWindow* / NSWindow* / HWND
  getter browser : Void*  # WebKitWebView* / WKWebView* / ICoreWebView2Controller*

  def initialize(title : String, debug : Bool)  # window created hidden; raises Error
  def min_size=(size : {Int32, Int32})
  def size=(size : {Int32, Int32})
  def add_init_script(js : String)              # document start, top frame, before page scripts; before load
  def load(files : Hash(String, String))        # serves files, shows index.html (see "Page loading")
  def on_message(&block : String ->)            # raw string the page posted, called on the UI thread
  def eval(js : String)                         # UI thread only, fire and forget
  def dispatch(&block : ->)                     # any thread
  def show
  def run                                       # blocks until terminate
  def terminate                                 # any thread
  def destroy
end
```

Shared code in `web_view.cr` (unit-tested without a window):
- **dispatch queue**: `Mutex` + `Deque(Proc(Nil))`; `dispatch` pushes and calls the platform `wake` only if the
  queue was empty; the platform wakeup callback calls `drain`, which swaps the deque out under the lock and runs
  each proc outside it (rescuing and logging, nothing may raise into C). `terminate` is a dispatch.
- **bridge script**, added by `WebView` before any app init script, platform post function injected:
  ```js
  (() => {
    const post = /* platform */;
    const pending = new Map(); let next = 0;
    window.__call = (action, payload) => new Promise((resolve, reject) => {
      const id = ++next; pending.set(id, { resolve, reject });
      try { post(JSON.stringify({ id, action, payload })); } catch (e) { pending.delete(id); reject(e); }
    });
    window.__reply = (id, result) => { const p = pending.get(id); if (p) { pending.delete(id); p.resolve(result); } };
  })();
  ```
  Post functions: `s => window.webkit.messageHandlers.radbas.postMessage(s)` (GTK, macOS),
  `s => window.chrome.webview.postMessage(s)` (WebView2).

### Bridge (`Api`)
- `on_message` parses `{id, action, payload}`; malformed → log and drop (with a known `id`, reply an error).
- `Sync`: route and reply right away. `Async`: worker, reply via `dispatch`. `Deferred`: `dispatch`, route, reply.
  Reply = `eval("__reply(#{id}, #{result.to_json})")`. `close` keeps its meaning (later replies dropped).
- `publish` unchanged (`__message`).
- JS (`js/src/api.ts`, `globals.ts`, `bootstrap.ts`): `call()` becomes `__call(action, payload)` plus the
  `{error: true}` → `ApiError` mapping; `__settle`, `__pending`, the id map and the `id` parameter go away. The
  dev bridge already matches the new `__call` signature.

### Page loading
- The page is a normal Vite build (code splitting, assets as files, `public/`). The `radbasView()` plugin only adds
  a CSP `<meta>` to `index.html`, right after the charset: `script-src 'self'`, images / fonts / media / requests
  from `'self'` (plus data and blob URLs), nothing remote.
- `Page` is every file of `dist/` as `Hash(String, Bytes)`, keys relative with `/`. `embed_page` gets them from
  `{{ run("./page_files", dir) }}` (`src/radbas-view/page_files.cr`), which prints a hash literal of string
  literals (`\xHH` for bytes that aren't UTF-8), so binary files work and the bodies sit in read-only data.
- Backends serve the files under their own origin (`WebView.resource` maps a URL path to status, MIME type
  and body; 404 for unknown files) and navigate to `<origin>index.html`.

### Outside `WebView`
- `App#open_window`: `WebView.new(name, debug)`, `NativeWindow.new(view)`, background, frameless, icon,
  placement, size, `view.show`, `load`, `run`. The ordering comments in `app.cr` go.
- `NativeWindow#initialize(@view : WebView)`; `close_requested` fallback calls `@view.terminate`.
- `App#fail`: `ex.is_a?(WebView::Error)`.
- Transition: platforms not yet ported use `web_view/shard.cr`, an adapter implementing `WebView` on the shard
  (the bridge script is added with `view.init`, the post function is a shard binding `__radbasPost` whose
  callback forwards the string to `on_message` and returns `null`; `show` is a no-op there). `require "webview"`
  lives only in that file, required `{% unless flag?(:linux) %}` (extended as platforms land), so a native
  platform doesn't link libwebview.

## Phases

### [x] Phase 1: `WebView` interface + new bridge, on top of the shard (all platforms)
- `web_view.cr` (interface, dispatch queue, bridge script) and `web_view/shard.cr` (adapter)
- port `App`, `Api`, `NativeWindow` (incl. `win32.cr`'s `native_handle(UI_WIDGET)`: keep a `widget` getter in
  the adapter until phase 4 removes `fill_host_windows`)
- JS: new `__call` / `__reply`, simplified `call()`, update `globals.ts`, `bootstrap.ts`; rebuild the template page
- specs: dispatch queue (order, coalesced wake, proc that raises, from other threads), message decode (valid,
  missing id, wrong types), reply encoding; update `spec/api_router_spec.cr` if `Api` signatures move
- verify: `crystal spec`, `bin/ameba`, js lint/typecheck, run `template/` on Linux: behaves as before

### [x] Phase 2: Linux (GTK 3 + webkit2gtk-4.1)
`src/radbas-view/web_view/gtk.cr`; extend `LibGtk` in `native_window/gtk.cr`, whose `@[Link]`s become real:
`@[Link(pkg_config: "gtk+-3.0")]`, `@[Link(pkg_config: "webkit2gtk-4.1")]` (drop 4.0).
- init: `gtk_init_check(nil, nil)` → `Error` on failure; DMA-BUF workaround (upstream `dmabuf.hh`): set
  `WEBKIT_DISABLE_DMABUF_RENDERER=1` when WebKit >= 2.42, the variable is unset, `WAYLAND_DISPLAY` is unset, the
  GDK display is X11 and the NVIDIA driver is loaded (`/sys/module/nvidia`)
- window: `gtk_window_new(GTK_WINDOW_TOPLEVEL)`, title; `"destroy"` → `terminate`; not shown
- web view: `webkit_user_content_manager_new`, `webkit_web_view_new_with_user_content_manager`,
  `webkit_user_content_manager_register_script_message_handler(m, "radbas")`,
  `g_signal_connect_data(m, "script-message-received::radbas", cb, nil, nil, 0)`; cb:
  `webkit_javascript_result_get_js_value` → `jsc_value_to_string` → copy → `g_free`. Settings:
  `javascript_can_access_clipboard`; debug → `enable_developer_extras`, `enable_write_console_messages_to_stdout`.
  `gtk_container_add(window, view)`, `gtk_widget_show(view)`, `gtk_widget_grab_focus(view)`
- init scripts: `webkit_user_script_new(js, INJECT_TOP_FRAME, INJECT_AT_DOCUMENT_START, nil, nil)`,
  `webkit_user_content_manager_add_script`, `webkit_user_script_unref`
- `load`: `webkit_web_context_register_uri_scheme(context, "radbas", ...)`, registered as secure and CORS
  enabled in the context's security manager, answered with `webkit_uri_scheme_response_new` +
  `finish_with_response` (status and content type); `webkit_web_view_load_uri("radbas://app/index.html")`
- `eval`: `webkit_web_view_evaluate_javascript(view, js,
  len, nil, nil, nil, nil, nil)` (skip while `webkit_web_view_get_uri` is null)
- `min_size=`: `gtk_widget_set_size_request(window, w, h)`; `size=`: `gtk_window_set_default_size` before
  show, `gtk_window_resize` after; `show`: `gtk_widget_show(window)`
- wake: `g_idle_add_full(G_PRIORITY_HIGH_IDLE, drain_cb, nil, nil)` returning `G_SOURCE_REMOVE`
- run: `g_main_loop_new(nil, 0)` + `g_main_loop_run`; terminate: dispatch `g_main_loop_quit`
- destroy: disconnect signals, `gtk_widget_destroy(window)`, then `while g_main_context_pending(nil);
  g_main_context_iteration(nil, 0); end` so it actually closes
- `native_window/gtk.cr`: remove what only existed because webview showed the window first (titlebar "after
  shown"), configure before `show`; the `"draw"` override, pinch `"event"` filter, `background_color` stay
- `bin/radbas-view`: no `lib/webview` needed on Linux (macOS `ar` step stays until phase 3)
- verify: spec; `ldd` of the built app shows no libstdc++; run `template/` through "Verification"; also run
  under X11 (`GDK_BACKEND=x11`) and Wayland

### [x] Phase 3: macOS (AppKit + WebKit) — on the Mac
First move `LibObjC` / `ObjC` out of `native_window/cocoa.cr` into `native_window/cocoa_lib.cr` (like `gtk_lib.cr`,
`win32_lib.cr`), required by both cocoa files. The shared part already has `load` / `load_url`, `serve`, `receive` and
`loaded?` (see the class comment in `web_view.cr`); the backend implements `ORIGIN`, `navigate`, the scheme handler
calling `serve(path)` and the script handler calling `receive(body, source)` with the frame's URL
(`[[[message frameInfo] request] URL] absoluteString`).

`src/radbas-view/web_view/cocoa.cr` on top of `LibObjC` / `ObjC.send` in `cocoa_lib.cr`. Add
`objc_allocateClassPair`, `objc_registerClassPair`, `objc_lookUpClass`, `class_addProtocol`, `objc_getProtocol`,
`objc_autoreleasePoolPush/Pop`, `dispatch_async_f` + the `_dispatch_main_q` symbol (`dispatch_get_main_queue()`
is a macro for `&_dispatch_main_q`); link `framework: "WebKit"`.
- own classes (registered once, `objc_lookUpClass` first), methods as non-closure Crystal procs that find the
  instance through the class var; `BOOL` as `UInt8` like `cocoa.cr`:
  - `RadbasAppDelegate` (NSResponder): `applicationDidFinishLaunching:`, `applicationShouldTerminate:` →
    `close_requested`, returns `NSTerminateCancel`
  - `RadbasWindowDelegate` (NSObject): `windowShouldClose:` → `close_requested`, returns NO;
    `windowWillClose:` → `terminate`
  - `RadbasScriptHandler` (NSObject + `WKScriptMessageHandler`):
    `userContentController:didReceiveScriptMessage:` → `[[message body] UTF8String]` → `on_message`
- launch: first try the simple way: set the delegate, `[NSApp finishLaunching]`, create the window. If
  activation, menu or key focus misbehave, fall back to upstream's way (`[NSApp run]` once, stop it in
  `applicationDidFinishLaunching:` by `stop:` + an empty application-defined event). Record the outcome in the
  decisions log. When not in an `.app` bundle (`[[NSBundle mainBundle] bundlePath]` hasSuffix ".app"):
  `setActivationPolicy: Regular` then `activateIgnoringOtherApps: YES`
- window: `initWithContentRect:styleMask:backing:defer:` (titled, closable, miniaturizable, resizable; full-size
  content view from the start when frameless), `setReleasedWhenClosed: NO`, delegate
- web view: `WKWebViewConfiguration`; preferences `setValue:forKey:` with `[NSNumber numberWithBool:YES]` for
  `javaScriptCanAccessClipboard`, `DOMPasteAllowed`, and `developerExtrasEnabled` when debug;
  `addScriptMessageHandler:name:@"radbas"`; `initWithFrame:configuration:`; debug → `setInspectable:YES` where
  it responds (13.3+); container `NSView` (autoresizes subviews, web view width/height sizable) as content view so
  the inspector can dock; `browser` getter = WKWebView
- init scripts: `WKUserScript initWithSource:injectionTime:AtDocumentStart forMainFrameOnly:YES`, `addUserScript:`
- `load`: own class `RadbasSchemeHandler` (NSObject + protocol `WKURLSchemeHandler`), set on the configuration
  before the web view is created: `setURLSchemeHandler:forURLScheme:@"radbas"`. `webView:startURLSchemeTask:`
  → `[[task request] URL]` path → `WebView.resource` → `NSHTTPURLResponse
  initWithURL:statusCode:HTTPVersion:headerFields:` (`Content-Type`, `Content-Length`), `didReceiveResponse:`,
  `didReceiveData:` (`NSData dataWithBytes:length:`), `didFinish`; `webView:stopURLSchemeTask:` does nothing
  (answers are synchronous). Then `loadRequest:` with `radbas://app/index.html`. Check that the origin is
  `radbas://app` (not `null`) and localStorage works (smoke test prints both)
- `eval`: `evaluateJavaScript:completionHandler:nil`
- wake: `dispatch_async_f(&_dispatch_main_q, nil, drain_cb)`
- run: `[NSApp run]`; terminate: `stop:` + post an empty `NSEventTypeApplicationDefined` event at start
- autorelease pool around setup and in drain; retain what we keep, release in `destroy`
- `native_window/cocoa.cr`: `hook_close` no longer patches webview's classes; `frameless!` / `background=` before
  show, drop the "after `Webview#size`" ordering. `bin/radbas-view`: drop the `ar rcs ...libwebview.o.a` step
- `App#open_window` calls `size=` before `frameless!` and both before `show`; if WKWebView needs another order, say
  why in the comment there
- verify on arm64 (x86_64 too if available): spec, "Verification", Cmd+Q, Dock "Quit", app bundle and plain binary,
  `RADBAS_VIEW_DEV_URL` with `pnpm dev`

### [x] Phase 4: Windows (Win32 + WebView2) — on the Windows machine
`src/radbas-view/web_view/win32.cr`, extending `win32_lib.cr` (`LibWin32`, `LibCom`, `Com`, `WebView2`).
- process: `CoInitializeEx(nil, COINIT_APARTMENTTHREADED)`; DPI awareness with upstream `dpi.hh` fallbacks
  (`SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)` → `SetProcessDpiAwareness` → `SetProcessDPIAware`,
  loaded dynamically)
- **top-level window** (own class, brush in the app color, created hidden, instance via `GWLP_USERDATA` from
  `WM_NCCREATE`): parent of the WebView2 controller. `WM_SIZE` → `put_Bounds(client rect)`; `WM_MOVE` →
  `NotifyParentWindowPositionChanged`; `WM_ACTIVATE` → `MoveFocus(PROGRAMMATIC)`; `WM_GETMINMAXINFO` → min size
  at the window's DPI; `WM_DPICHANGED` → apply the suggested rect; `WM_DESTROY` → terminate. Dark title bar:
  check what `NativeWindow#background=` already does with DWM before porting `theme.hh`. `NativeWindow`'s
  subclass keeps frameless / hit testing / close request.
- **message-only window** (`HWND_MESSAGE`): `WM_APP` → `drain`. wake = `PostMessageW(msg_hwnd, WM_APP, 0, 0)`.
  Modal loops (dialogs) still deliver it; the visible window's proc never sees it.
- **loader** (decide first, record in the log): recommended is Microsoft's `WebView2LoaderStatic.lib` from the
  `Microsoft.Web.WebView2` NuGet package at a pinned version (x64 and arm64), vendored or fetched by
  `bin/radbas-view.bat` with a checksum, linked statically; calls the documented
  `CreateCoreWebView2EnvironmentWithOptions`. Fallback if that's impractical: port upstream `loader.hh`
  (registry lookup + `EmbeddedBrowserWebView.dll`). No runtime → `WebView::Error` (keeps the hint in `App#fail`).
- user data folder: `AppDirs.state(id) / "WebView2"`
- **COM callbacks**: one generic helper in `Com`: struct `{vtbl : Void*, refs : Int32, ...}` allocated with
  `GC.malloc_uncollectable`, vtable of non-closure procs (`QueryInterface` for IUnknown + the handler IID,
  `AddRef`, `Release` freeing at 0, `Invoke`). Handlers: environment completed, controller completed,
  WebMessageReceived (`TryGetWebMessageAsString`, `CoTaskMemFree`), PermissionRequested (allow `CLIPBOARD_READ`),
  AddScriptToExecuteOnDocumentCreated completed. IIDs from upstream `iid.hh` / WebView2.h, vtable slots next to
  the existing `WebView2` constants. Retry environment creation on `HRESULT_FROM_WIN32(ERROR_INVALID_STATE)`
  like upstream.
- creation: pump `GetMessageW` in `initialize` until the controller arrived or failed; same per init script, so
  scripts are registered before `load`. Then settings (`AreDevToolsEnabled` = debug, `IsStatusBarEnabled` off),
  `put_IsVisible(true)`, initial bounds
- `load`: no custom scheme registration (that needs `ICoreWebView2EnvironmentOptions4` and
  `ICoreWebView2CustomSchemeRegistration` objects); use the reserved `.localhost` domain instead:
  `AddWebResourceRequestedFilter("https://radbas.localhost/*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL)` +
  `add_WebResourceRequested` (one more COM handler): `get_Request` → `get_Uri` → path → `WebView.resource` →
  `environment.CreateWebResourceResponse(stream, status, reason, "Content-Type: ...")` with the body in
  `SHCreateMemStream`, `put_Response`. Then `Navigate("https://radbas.localhost/index.html")`. No 2 MB limit.
- `eval`: `ExecuteScript(js, nil)`
- run: `GetMessageW` loop until `WM_QUIT`; terminate: dispatch `PostQuitMessage(0)`
- destroy: `controller.Close`, release COM pointers, destroy both windows, `CoUninitialize`
- `native_window/win32.cr`: `fill_host_windows` and the brush workaround go; `background=` before show.
  `bin/radbas-view.bat`: drop the `lib\webview` check and `WEBVIEW_DLL`
- verify: spec, "Verification", runtime missing (VM or renamed key) shows the error dialog, oldest supported
  runtime, moving between monitors with different DPI

### [x] Phase 5: remove the shard (done before phase 3)
- delete `web_view/shard.cr`, drop `webview` from `shard.yml` / `shard.lock` and the `lib/webview` checks
- README: replace the webview/naqvis mention, list system requirements (webkit2gtk-4.1; WebView2 Runtime)
- grep leftovers: `Webview`, "webview's" in comments (`api_handler.cr`, `native_window.cr`, `ui_thread.cr`)
- page loading without the bootstrap: delete `js/src/bootstrap.ts`, `bootstrap.js` in the plugin, the
  `fs/load_file` handler (`FileHandler`), the CSP hashes (`script-src 'self'` is enough), the `-Dwebview_shard`
  flag. Let the plugin build normally: code splitting on, assets as files (drop `codeSplitting: false`,
  `assetsInlineLimit`, the "only app.js and style.css" check, and the fixed tags if Vite's own are fine).
  `embed_page` then embeds every file in `dist/` (macros can't list directories: a small `{{ run(...) }}` helper
  that prints a hash literal of the folder's files), binary assets included (`Page` files as `Bytes` or base64).

## Verification (per platform)
- `crystal spec`, `bin/ameba`, JS lint/typecheck
- `crystal run spec/manual/bridge_smoke.cr` prints `OK` and exits 0 (opens a window briefly, quits on its own)
- run `template/`:
  - no white flash, opens at the restored placement, frameless from the first frame
  - page from the app's origin: the smoke test prints `url`, `origin`, `secure`, `storage` (localStorage) and
    `uncaught` (should be `Error: boom`, not `Script error.`), and checks a stylesheet and a module in
    `assets/`, a dynamic import and a binary image
  - bridge: sync, async and deferred calls, a handler that raises → `ApiError` in JS, `api.publish` → `topic$`
  - `window.__debug` / `window.__radbasView` set before page scripts
  - drag, edge resize, minimize / maximize / restore, `windowState$` follows OS snapping
  - open / save dialogs
  - close button, Alt+F4 / Cmd+Q: placement saved, exit code 0
  - zoom (Ctrl + wheel, Ctrl +/-, pinch) disabled
  - dev tools in debug builds only
  - Windows: end the WebView2 browser process (`msedgewebview2.exe` without `--type=`) in Task Manager: error
    dialog, the placement saved, exit 0; end the `--type=renderer` process: the page loads again

## Decisions log
(append: date, platform, decision, reason)

- 2026-11-23, all: the shard adapter transports page messages through a webview binding `__radbasPost` (its
  promise is ignored); replies and publishes go through `eval` like on the native backends.
- 2026-11-23, all: `Api` checks `close` again when a dispatched reply or publish runs, not only when queuing,
  so nothing touches the view after `close` (matches the documented behaviour of deferred handlers).
- 2026-11-23, Linux: the DMA-BUF workaround checks only the GDK display type (`GdkX11Display`) and
  `/sys/module/nvidia`, not upstream's environment heuristics for Wayland (`WAYLAND_DISPLAY`,
  `XDG_SESSION_TYPE`, `DESKTOP_SESSION`): what matters is the backend GDK actually uses, which also covers
  `GDK_BACKEND=x11` inside a Wayland session.
- 2026-11-23, Linux: shards has no per-platform dependencies, so `shards install` still fetches and builds the
  webview shard on Linux until phase 5; the Linux build just doesn't link it anymore. `bin/radbas-view` checks
  for `lib/radbas-view` instead of `lib/webview`.
- 2026-11-23, Linux: `NativeWindow#frameless!` only does the hide / unrealize dance when the window is already
  shown; `App` calls it before `WebView#show`, so normally it doesn't.
- 2026-11-23, all: the page is served from the app's own origin instead of `set_html` (see "Page loading"). Found
  while testing: under `set_html` the page's origin is `null`, localStorage throws `SecurityError` and WebKit
  reports uncaught errors as "Script error."; served from `radbas://app/` on Linux it has a secure origin,
  localStorage works and errors keep their message. The bootstrap stays only for the shard path.
- 2026-11-23, Windows: loader ported from upstream `loader.hh` (`web_view/win32_loader.cr`): registry lookup of the
  stable runtime (HKLM, then HKCU, 32 bit view), `EBWebView\<arch>\EmbeddedBrowserWebView.dll`,
  `CreateWebViewEnvironmentWithOptionsInternal`. `WebView2LoaderStatic.lib` (NuGet 1.0.4314.35, BSD) links and works,
  but is 11 MB per architecture (7 MB without debug info), too much to vendor, and fetching it at install time
  wasn't wanted. Escape hatch if Microsoft changes the internal export: a `WebView2Loader.dll` in the exe's folder
  (`LOAD_LIBRARY_SEARCH_APPLICATION_DIR` only, not PATH) is used instead.
- 2026-11-23, Windows: no retries on environment / controller failure (upstream retries 60 x 200 ms); a failure
  raises `WebView::Error` with the HRESULT, `ERROR_INVALID_STATE` gets a hint about the shared user data folder.
  `App#fail` no longer appends its "Is the WebView2 Runtime installed?" hint, the loader's message says so itself.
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
- 2026-11-23, Windows: COM handlers are one generic `Com.callback(iid) { |a, b| }` (IUnknown + `Invoke(a, b)`):
  allocated with `GC.malloc`, kept in a class-level set until the last `Release` (Crystal binds no
  `GC_malloc_uncollectable`). `put_Bounds(RECT)` passes the 16 byte struct as a pointer on x64 and as two registers on
  arm64 (procs don't get C ABI struct lowering).
- 2026-11-23, Windows: the page comes from `https://radbas.localhost/` via `WebResourceRequested`, with
  `Cache-Control: no-store` (WebView2 may cache intercepted responses). Page messages are accepted only from that
  origin: any page the web view navigates to has `chrome.webview.postMessage`. (GTK has no such check yet.)
- 2026-11-23, Windows: dark caption (`DWMWA_USE_IMMERSIVE_DARK_MODE`) follows the app color's luminance, not the
  system theme like upstream's `theme.hh`: the caption color is the app color on Windows 11 anyway.
- 2026-11-23, Windows: `-Dwebview_shard` is Linux only now; the Win32 `NativeWindow` no longer has a fallback for
  webview's extra host window.
- 2026-11-23, Windows: verified on Windows 11 (runtime 157, 175 %, one monitor): smoke test (debug and release),
  specs, template in debug and release: first frame in the app color, frameless from the start, maximize / restore,
  placement round trip incl. maximized, first run size, close request saves the placement and exits 0. Not verified
  yet: missing runtime, a second monitor with another DPI, arm64, dialogs and keyboard (Alt+F4) by hand.
- 2026-11-23, Windows: `add_ProcessFailed` is handled. Found while testing: the RivaTuner Statistics Server overlay
  (`RTSSHooks64.dll`, MSI Afterburner) injects into `msedgewebview2.exe` and crashed the browser process (Crashpad
  dumps in `<state>\WebView2\EBWebView\Crashpad\reports`). That left the frameless window empty, with no way to close
  it. Now a browser process exit logs the exit code, shows an error dialog and posts `WM_CLOSE` (so `quit` saves the
  placement); a main frame renderer exit reloads the page, unless the last reload was less than 10 s ago; other
  kinds are only logged. Slots and IIDs checked against WebView2.h of SDK 1.0.4314.35. Unused Win32 bindings
  (leftovers from fixing up webview's windows) were removed from `win32_lib.cr`.
- 2026-11-23, all: phase 5 done before phase 3. The shard, `web_view/shard.cr`, the bootstrap, `fs/load_file` and
  `-Dwebview_shard` are gone, so macOS doesn't compile (`web_view.cr` raises at compile time) until
  `web_view/cocoa.cr` exists. Phase 3 also has to rewrite what `native_window/cocoa.cr` still does for webview
  (`hook_close` patching `WebviewNSWindowDelegate` / `WebviewAppDelegate`, `frameless!` after `size=`, the ordering
  comments in `App#open_window`). The `ar` step in `bin/radbas-view` is already gone.
- 2026-11-23, all: `Page#files` are `Bytes`; `embed_page` runs `page_files.cr` at compile time, which prints the files as
  string literals rather than `Bytes.literal` (compiles fast, no decoding at startup) or base64. `MIME.register` for
  `.html`, `.js`, `.mjs`, `.css` moved to `web_view.cr` (same types on every platform).
- 2026-11-23, all: the Vite plugin no longer touches the build options; its `entry` option is gone (Vite builds from
  `index.html` and writes its own tags, `/assets/...` with `crossorigin`, which work under the app's origin). The
  CSP `<meta>` goes after `<meta charset>` (or right after `<head>`).
- 2026-11-23, Linux: verified the smoke test (with Vite's tag shapes, a dynamic import and a PNG), specs, and the
  template build (2 files in `assets/`, no CSP or 404 messages). Windows: the `Bytes` change in `web_view/win32.cr`
  cross-compiles (`--cross-compile --target x86_64-pc-windows-msvc`) but hasn't run yet; run the smoke test and the
  template there.
- 2026-11-23, all: cleanup before phase 3. `load`, `@files`, the 404 / 500 handling (`serve`) and the "loaded yet?"
  check for `eval` moved into the shared `web_view.cr`; backends only implement `navigate` and the native
  request / response plumbing. `receive(message, source)` drops messages from other origins on every platform
  (GTK passes the main frame's URL; frames are blocked by the CSP). `WebView.new` gets the state folder, the
  WebView2 backend picks its `WebView2` subfolder. GTK bindings are one `native_window/gtk_lib.cr` (`LibGtk`,
  `LibCairo`, `LibWebKit` for `webkit_*` / `jsc_*` only) instead of two overlapping libs.
- 2026-11-23, all: debug builds (compile time, `DEBUG`) load the page from `RADBAS_VIEW_DEV_URL` if it's set, so the
  Vite dev server runs in the app's window with the real handlers and hot reload; its origin is the one allowed
  to post. Release builds ignore it, also with `debug: true`. Verified on Linux (scratch app: the call from the dev
  origin answered, a post from another origin ignored; template loads from `pnpm dev`). Windows: cross-compiles,
  not run yet.
- 2026-11-24, macOS: launch the simple way: `WebView.new` sets the app delegate, the activation policy (plain binaries
  only) and calls `[NSApp finishLaunching]`; `show` activates a plain binary. No "run until launched" and no
  `applicationDidFinishLaunching:`. Plain binary and bundle (`open`) come to the front, the page has key focus
  (`focus` in the smoke test's `env`) and the menu works with it.
- 2026-11-24, macOS: `ObjC.send` calls objc_msgSend through a proc, which gets no C ABI struct lowering. NSSize and
  NSPoint go as two Float64 (that matches the C ABI on arm64 and x86_64). Calls passing or returning an NSRect use
  typed lib funs that are linker aliases of objc_msgSend (`-Wl,-alias,_objc_msgSend,_radbas_objc_msgSend_...` in
  `cocoa_lib.cr`), because Crystal allows one declaration per C symbol. On x86_64 the rect getter aliases
  `objc_msgSend_stret`. x86_64 cross-compiles but hasn't been linked or run.
- 2026-11-24, macOS: the delegate classes (`RadbasAppDelegate`, `RadbasWindowDelegate`) live in `web_view/cocoa.cr`;
  `NativeWindow#hook_close` sets `WebView#on_close_request`. `applicationShouldTerminate:` always answers
  `NSTerminateCancel` and quits through `terminate` (otherwise AppKit calls `exit()` before the teardown); this also
  cancels a logout, as before. `WKScriptMessageHandler` isn't registered with the runtime (`objc_getProtocol` returns
  nil), so protocols are only added when they exist; WebKit doesn't check.
- 2026-11-24, macOS: `frameless!` keeps the content size, so the page keeps the size `size=` gave it and the window
  loses the title bar's height (like Windows). `size=` centers the hidden window, `placement=` then moves it.
- 2026-11-24, macOS: `state_dir` is unused: WKWebView keeps its data (localStorage, caches) in
  `~/Library/WebKit/<bundle id or binary name>`.
- 2026-11-24, macOS: wake is `dispatch_async_f` on the main queue as planned. A dialog from a deferred handler runs
  inside a main-queue block, so blocks dispatched meanwhile (async replies, `publish`) wait until it closes, the same
  as with the shard (README says so). If that matters later: a run loop source or `performSelectorOnMainThread:` in
  the common modes would deliver during modal loops.
- 2026-11-24, macOS: verified on arm64 (macOS 26.7, Crystal 1.22.3): specs, ameba, the smoke test in debug and
  release (origin `radbas://app`, secure, localStorage, `Error: boom`), the smoke test from `RADBAS_VIEW_DEV_URL`
  (`http://localhost`), the template from `pnpm dev`, as a plain binary and as a release bundle: first run 1100x720
  and centered, the placement round trip, a quit Apple Event (the Dock "Quit" path) saves the placement and exits 0,
  no libc++ linked. Not verified yet (needs someone at the keyboard): close button, Cmd+W, Cmd+Q, drag, maximize,
  dialogs, inspector docking, no white flash; x86_64.
- 2026-11-24, macOS: `maximize` / `restore` don't use `zoom:`. Its animation is a blocking loop in which the web
  content process can't deliver frames, so the page got one `resize` at the end and the window grew around the old
  frame (from any context, not only inside a sync handler). They animate `setFrame:display:` through the window's
  `animator` instead (the page gets a `resize` every frame, measured 15 per animation) and remember the frame before
  maximizing; without one (started maximized) `restore` goes to 3/4 of the screen, centered. AppKit's own zoom
  (Option + green button, double click on a native title bar) is redirected there through
  `windowShouldZoom:toFrame:` → `WebView#on_zoom`, so both ways agree on the frame to go back to.
