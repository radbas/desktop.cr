# Building and shipping

How to build a release of the app on each platform, and what to do with the result.

## Build

```sh
bin/radbas-desktop build            # Linux, macOS
bin\radbas-desktop.bat build        # Windows
```

The script builds the page (`pnpm install` and `pnpm build` in `view/`, embedded at compile time) and then the app,
in release mode. It reads the name, id and bundle id from `radbas-desktop.env`, and the version from `shard.yml`.

Run `shards install` before the first build. That also puts the script in `bin/`. The script doesn't install shards
itself, because that would replace the script while it runs.

| Platform | Output                                           |
| -------- | ------------------------------------------------ |
| Linux    | `build/<id>`, `build/<id>.desktop`, `build/<id>.png` |
| macOS    | `build/<name>.app`                               |
| Windows  | `build\<id>.exe`                                 |

## Icons

| File                 | Used for                                       |
| -------------------- | ---------------------------------------------- |
| `src/assets/app.png` | Linux, the macOS bundle; ideally from a 1024px source |
| `src/assets/app.ico` | the Windows exe                                |

## Prerequisites

### Linux

The GTK 3 and WebKitGTK development packages:

- Arch: `pacman -S gtk3 webkit2gtk-4.1`
- Debian / Ubuntu: `apt install libgtk-3-dev libwebkit2gtk-4.1-dev`
- Fedora: `dnf install gtk3-devel webkit2gtk4.1-devel`

### macOS

The Xcode command line tools: `xcode-select --install`.

### Windows

Nothing besides Crystal and pnpm. The web view talks to the Microsoft Edge WebView2 Runtime directly, so no
`WebView2Loader.dll` is needed. If a `WebView2Loader.dll` is next to the exe, it's used instead.

The exe icon and version info (Properties → Details) need `rc.exe` from the Windows SDK, so run the build from a
Developer Command Prompt. Without it the build still works, but the exe has no icon or version in Explorer. The
resource script is `assets/app.rc` in the shard.

## Ship

### Linux

To install for the current user:

```sh
install -Dm755 build/my-app ~/.local/bin/my-app
install -Dm644 build/my-app.desktop ~/.local/share/applications/my-app.desktop
install -Dm644 build/my-app.png ~/.local/share/icons/hicolor/64x64/apps/my-app.png
```

Install the `.desktop` file: on Wayland, the window's icon and name come from it.

Users need GTK 3 and WebKitGTK 4.1 2.40 or later, see [Platforms](reference/platforms.md#system-requirements).

### macOS

The bundle is signed ad-hoc, which is enough to run it locally. Distributing it needs a Developer ID certificate and
notarization.

### Windows

The exe is all there is. Users need the WebView2 Runtime, which is preinstalled on Windows 11 but not always on
Windows 10. Without it the app shows an error dialog and exits.

## See also

- [Updating](updating.md)
- [Platforms](reference/platforms.md)
