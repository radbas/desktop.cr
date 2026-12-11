# Crystal API

Everything an app uses from the `radbas-desktop` shard. The guides show how the pieces fit together; this page lists
them. The doc comments in `src/` have the details.

```crystal
require "radbas-desktop"
require "radbas-desktop/plugins/dialog" # optional, see Plugins
require "radbas-desktop/plugins/shell"  # optional
```

## `Radbas::Desktop.app_info(path = "../radbas-desktop.env")`

A macro that reads the app's name, id and bundle id from the env file at compile time, and the version from the app's
`shard.yml`. Returns an `AppInfo` (`name`, `id`, `bundle_id`, `version`).

The path is relative to the calling file. The compile fails with a message if a key is missing or unknown, or the id
isn't usable as a file name.

The env file has one `KEY=value` per line:

| Key         | What                                                                 |
| ----------- | -------------------------------------------------------------------- |
| `NAME`      | shown name: window titles, the macOS app menu and bundle             |
| `ID`        | file name: the binary, the state folder, the `.desktop` file          |
| `BUNDLE_ID` | reverse-DNS id: the macOS bundle, the WebKit profile on macOS        |

No quotes, no spaces around `=`, everything after the first `=` is the value, `#` starts a comment line.

## `Radbas::Desktop.embed_page(path = "../view/dist")`

A macro that embeds every file of the built page at compile time, binary ones included. The path is relative to the
calling file. It doesn't build the page, so build it first. The web view serves the files from the app's own origin
(see [Platforms](platforms.md#page-origin)) and opens `index.html`.

## `Radbas::Desktop::App`

### `App.new(info, page, **options)`

| Option           | Default             | What                                                                         |
| ---------------- | ------------------- | ---------------------------------------------------------------------------- |
| `size:`          | `{800, 600}`        | initial size of the page                                                     |
| `min_size:`      | `{640, 480}`        | the user can't make the window smaller                                       |
| `frameless:`     | `false`             | hide the native title bar, the page draws its own, see [Custom title bar](../custom-title-bar.md) |
| `fixed_size:`    | `false`             | the user can't resize or maximize the window, and `size:` is also its smallest; frameless, it has no native buttons, see [A widget window](../custom-title-bar.md#a-widget-window) |
| `on_top:`        | `false`             | stays above other apps' windows (not on Wayland)                             |
| `first_mouse:`   | `true`              | the first click on an unfocused window also reaches the page; `false`: it only focuses (macOS only, see [platforms](platforms.md#first-click)) |
| `color:`         | `{255, 255, 255}`   | window and web view background (`UInt8` RGB), keep it in sync with the page   |
| `icon:`          | `nil`               | PNG bytes, the window icon on X11 (the exe resource, bundle or `.desktop` file provide it elsewhere) |
| `confirm_close:` | `false`             | closing asks the page first, see [Closing and quitting](../closing-and-quitting.md) |
| `debug:`         | on unless `--release` | dev tools (F12, right click → Inspect) and debug logging                   |
| `workers:`       | `4`                 | threads for async handlers                                                   |

The window options (`size:`, `min_size:`, `frameless:`, `fixed_size:`, `on_top:`, `first_mouse:`, `color:`,
`icon:`, `confirm_close:`) are the main window's
and the defaults for the others.

### Methods

| Method                                    | Thread | What                                                                     |
| ----------------------------------------- | ------ | ------------------------------------------------------------------------ |
| `handle(name, type, mode: :sync) { \|value, call\| }` | before `run` | registers a handler, see [Calling Crystal](../calling-crystal.md). Raises `ArgumentError` for a name that's taken |
| `use(plugin)`                             | before `run` | registers a `Plugin`'s handlers                                    |
| `on_start { \|window\| }`                 | before `run` | runs on the UI thread once the main window exists, before its page loads (once) |
| `on_window_open { \|window\| }`           | before `run` | every window that opens, the main window included, before its page loads |
| `on_window_close { \|label\| }`           | before `run` | every window that closed, however it closed                              |
| `on_all_closed { }`                       | before `run` | the last window closed by itself: keep running instead of quitting      |
| `run`                                     | main | opens the main window (label `main`) and blocks until the app quits      |
| `open_window(label, path:, title:, size:, min_size:, frameless:, fixed_size:, on_top:, first_mouse:, color:, owner:, confirm_close:)` | UI | opens a window, or brings the open one with that label to the front; returns the `Window` |
| `window(label)`                           | any | the open window with that label, or nil                                 |
| `windows`                                 | any | the open windows, in the order they opened                               |
| `focused_window`                          | any | the window that was focused last, nil if it's closed                     |
| `publish(topic, payload)`                 | any | `onTopic(topic)` in every window's page                                  |
| `dispatch { }`                            | any | runs the block on the UI thread, soon. Does nothing before `run` and after quitting |
| `quit(force = false)`                     | any | asks every window to close; `force` closes them without asking           |
| `state_dir`                               | any | where logs and window placements go, see [Platforms](platforms.md#state-folder) |
| `info`                                    | any | the `AppInfo`                                                            |

"UI" means on the UI thread: in `on_start`, a sync handler or a `dispatch` block. `open_window` raises
`ArgumentError` for an invalid label (letters, digits, `_` and `-`) or a closed owner.

If startup in `run` fails, the error is logged and shown in a native dialog, and the process exits with 1.

## `Radbas::Desktop::Window`

| Member            | Thread | What                                                                      |
| ----------------- | ------ | ------------------------------------------------------------------------- |
| `label`           | any    | identifies the window while it's open, names its placement file           |
| `title`           | any    |                                                                           |
| `owner`           | any    | the window this one stays above, nil for a top-level window               |
| `children`        | any    | the windows that have this one as their owner                             |
| `closed?`         | any    | a closed window does nothing any more                                     |
| `publish(topic, payload)` | any | `onTopic(topic)` in this window's page, after what was sent to it before |
| `focus`           | any    | brings it to the front                                                    |
| `request_close`   | any    | like its close button: with `confirm_close`, the page decides             |
| `close`           | any    | closes it (and the windows it owns) without asking; its placement is saved |
| `native_handle`   | UI     | `GtkWindow*` (Linux), `NSWindow*` (macOS) or `HWND` (Windows); raises once it's closed |

## `Radbas::Desktop::Call`

The second block parameter of a handler.

| Member        | What                                                                                     |
| ------------- | ---------------------------------------------------------------------------------------- |
| `window`      | the window whose page called                                                             |
| `emit(data)`  | sends `data` to the call's `onMessage` in the page, in order and before the result. Thread safe, ignored once the handler returned |
| `cancelled?`  | true once the page aborted the call (`signal`)                                          |

## `Radbas::Desktop::HandlerMode`

| Value   | Runs                                                                                             |
| ------- | ------------------------------------------------------------------------------------------------ |
| `Sync`  | on the UI thread, in the order the calls arrived, blocking the UI while it runs. Required for anything that touches a window |
| `Async` | on a worker thread (`Fiber::ExecutionContext::Parallel`). Must not touch a window, except `publish`, `focus`, `close` and `request_close` |

Symbols work: `mode: :async`.

## `Radbas::Desktop::ApiError`

Raise it for expected failures in a handler: its message reaches the page as an `ApiError`. Any other exception is
logged and passed on with its message.

## `Radbas::Desktop::Plugin`

A module to include. `abstract def register(app : App) : Nil` registers the plugin's handlers and is called once by
`App#use`. See [Plugins](../plugins.md).

## `Radbas::Desktop::Dialog` (plugin)

`require "radbas-desktop/plugins/dialog"`

| Member                                                      | What                                                   |
| ----------------------------------------------------------- | ------------------------------------------------------ |
| `Dialog.open(window, title:, default_path:, filters:, multiple:, directory:)` | `Array(String)?`, the chosen paths, nil when cancelled |
| `Dialog.save(window, title:, default_path:, filters:)`      | `String?`, the chosen path, nil when cancelled         |
| `Dialog::FileFilter.new(name, extensions)`                  | a filter, e.g. `FileFilter.new("CSV", ["csv"])`        |
| `Dialog::AlreadyOpen`                                       | raised when a dialog is open already                   |
| `Dialog::Handler`                                           | the plugin, registers `dialog/open` and `dialog/save`  |

Call the dialogs on the UI thread (a sync handler). They work without the handler being registered.

## `Radbas::Desktop::Shell` (plugin)

`require "radbas-desktop/plugins/shell"`

| Member                              | What                                                                       |
| ----------------------------------- | -------------------------------------------------------------------------- |
| `Shell.open_url(url, window = nil)` | opens an http(s) or mailto URL with the default app. UI thread. Raises `ArgumentError` for any other URL |
| `Shell.allowed?(url)`               | whether `open_url` opens it: http(s) with a host, or mailto with an address |
| `Shell::Handler`                    | the plugin, registers `shell/open_url`                                     |

## Constants

| Constant                     | What                                                                  |
| ---------------------------- | --------------------------------------------------------------------- |
| `Radbas::Desktop::VERSION`   | the shard's version                                                   |
| `Radbas::Desktop::DEBUG`     | true unless built with `--release`                                    |
| `Radbas::Desktop::DEV_URL`   | `"RADBAS_DESKTOP_DEV_URL"`, see [Dev workflow](../dev-workflow.md) |
| `Radbas::Desktop::App::MAIN` | `"main"`, the label of the window `run` opens                         |
