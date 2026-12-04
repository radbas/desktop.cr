# Platforms

What differs between Linux, macOS and Windows.

## System requirements

What a built app needs on the user's machine:

| Platform | Needs                                                                                        |
| -------- | -------------------------------------------------------------------------------------------- |
| Linux    | GTK 3 and WebKitGTK 4.1 (`webkit2gtk-4.1`) 2.40 or later                                     |
| macOS    | macOS 11 or later (WKWebView is part of the system)                                          |
| Windows  | Windows 10 1703 or later and the Microsoft Edge WebView2 Runtime (preinstalled on Windows 11) |

Without the WebView2 Runtime, the app shows an error dialog and exits.

To build an app you need Crystal >= 1.22 and pnpm, plus what
[Building and shipping](../building-and-shipping.md#prerequisites) lists per platform.

## Web view

| Platform | Web view   |
| -------- | ---------- |
| Linux    | WebKitGTK  |
| macOS    | WKWebView  |
| Windows  | WebView2   |

The shard talks to them directly, with no C or C++ library in between.

## Page origin

The embedded page is served from the app's own origin, so localStorage works and uncaught errors arrive with their
details.

| Platform        | Origin                       |
| --------------- | ---------------------------- |
| Linux, macOS    | `radbas://app/`              |
| Windows         | `https://radbas.localhost/`  |

## State folder

`App#state_dir`, named after the `ID` of `radbas-view.env`:

| Platform | Folder                                     |
| -------- | ------------------------------------------ |
| Linux    | `$XDG_STATE_HOME/<id>` (`~/.local/state/<id>`) |
| macOS    | `~/Library/Application Support/<id>`      |
| Windows  | `%LOCALAPPDATA%\<id>`                      |

It contains:

| File                  | What                                                                        |
| --------------------- | --------------------------------------------------------------------------- |
| `app.log`, `app.log.1` | the app log, see [Logs and debugging](../logs-and-debugging.md)     |
| `window`              | size, position and maximized state of the main window                       |
| `window-<label>`      | the same for every other window label                                       |
| `WebView2` (Windows)  | the web view's profile: cache, localStorage                                 |

On Linux and macOS, the web view keeps its profile where WebKit puts it:

| Platform | Web view profile                                                                     |
| -------- | ------------------------------------------------------------------------------------ |
| Linux    | WebKit's default data and cache folders under `$XDG_DATA_HOME` / `$XDG_CACHE_HOME`   |
| macOS    | `~/Library/WebKit/<bundle id>` (the binary's name when it isn't bundled)             |

Wayland doesn't let apps place windows, so only the size is restored there.

## Frameless windows

| Platform | Title bar                                                     | Resizing                                              |
| -------- | ------------------------------------------------------------- | ----------------------------------------------------- |
| Windows  | removed                                                       | native on the left, right and bottom; the top via `win.resize('n')` etc. |
| Linux    | removed; the GTK shadow and rounded corners (theme radius) stay | native (GTK client-side decorations)                |
| macOS    | transparent, the traffic lights stay                          | native                                                |

`color:` also sets the caption and border color on Windows 11.

## Owner windows

An `owner:` window keeps the owned one above it on every platform. On Windows the owned window is also minimized
with it, and on macOS it moves with it.

## File dialogs

| Platform | Dialog                                                                                    |
| -------- | ----------------------------------------------------------------------------------------- |
| Windows  | `IFileOpenDialog` / `IFileSaveDialog`                                                     |
| Linux    | `GtkFileChooserNative` as a separate window: the desktop portal where there is one (Flatpak, KDE), GTK otherwise |
| macOS    | `NSOpenPanel` / `NSSavePanel` as a separate panel (not a sheet); no filter menu, the extensions of all filters are allowed |

## macOS menu

The app installs the app, Edit and Window menus once. Close and Minimize act on the focused window. Without an Edit
menu, Cmd+C, Cmd+V and the other editing shortcuts wouldn't reach the web view.

## Zoom

The window turns off the web view's own zoom in every build: WebView2 zoom and pinch, and WebKitGTK touchpad pinch.
`disableZoom()` blocks page zoom on top of that, see [Page defaults](../page-defaults.md).
