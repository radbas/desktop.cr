# radbas View

## Webview

This uses:

https://github.com/webview/webview

via the Crystal bindings https://github.com/naqvis/webview

The page in `view/` must be built first (`view/dist/*` is embedded at compile time).

## Build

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

`crystal run src/main.cr` builds without `--release`, which enables the dev tools.

`crystal spec` runs the tests.

## Frameless window

Opt-in via `FRAMELESS` in `src/main.cr`. The page then has to draw its own title bar.

| Platform | Title bar                      | Resizing                                              |
| -------- | ------------------------------ | ----------------------------------------------------- |
| Windows  | removed                        | native on left/right/bottom, top via `resize:n` etc.  |
| Linux    | removed, GTK shadow kept       | native (GTK client side decorations)                  |
| macOS    | transparent, traffic lights kept | native                                              |

`COLOR` sets the caption/border color (Windows 11) or the window background (macOS).

## JS API

`__call(action, payload)` returns a promise. Errors resolve to `{ error: true, message }`.

`__message(topic, data)` is called for `AppApi#publish`, if the page defines it.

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

### `fs/load_file`

Payload is a file name, returns `{ data, type }`.
