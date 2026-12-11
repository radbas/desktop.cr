# radbas Desktop

[![CI](https://github.com/radbas/desktop.cr/actions/workflows/ci.yml/badge.svg)](https://github.com/radbas/desktop.cr/actions/workflows/ci.yml)

Desktop apps with a web page as UI and Crystal behind it, in the platform's own web view: WebKitGTK on Linux,
WebView2 on Windows, WKWebView on macOS. No C or C++ library in between, the shard talks to them directly. Needs
Crystal >= 1.22.

```crystal
app = Radbas::Desktop::App.new(Radbas::Desktop.app_info, Radbas::Desktop.embed_page, frameless: true)
app.handle("greet", String) { |name| "hello #{name}" }
app.run
```

```ts
import { call } from '@radbas/desktop';

const greeting = await call<string>('greet', 'you'); // 'hello you'
```

System requirements of a built app:

- Linux: GTK 3 and WebKitGTK 4.1 (`webkit2gtk-4.1`) 2.40 or later
- macOS: macOS 11 or later (WKWebView is part of the system)
- Windows: Windows 10 1703 or later and the Microsoft Edge WebView2 Runtime (preinstalled on Windows 11)

This repo has three parts:

| Path        | What                                                                                                            |
| ----------- | --------------------------------------------------------------------------------------------------------------- |
| `/`         | the `radbas-desktop` shard: windows, JS bridge, built-in handlers, plugins, build script (`bin/radbas-desktop`) |
| `js/`       | the `@radbas/desktop` npm package: `call()`, windows, error forwarding, dev bridge, Vite plugin                 |
| `template/` | the starter app (Mithril page with its own title bar), copy it to start a new app                               |

An app only contains its own code: `src/main.cr`, its handlers, the page in `view/` and `radbas-desktop.env`. Updating
the framework means bumping the shard and the npm package, which always share the same version.

## Quickstart

1. Copy `template/` somewhere (`git archive HEAD template | tar x --strip-components=1 -C my-app`).
2. Point `shard.yml` and `view/package.json` at the released framework, and set the name and ids in
   `radbas-desktop.env`.
3. `shards install`, then `bin/radbas-desktop build`.

The details are in [Getting started](guide/getting-started.md).

## Features

- **Linux, macOS and Windows** in the platform's own web view, through direct bindings to GTK / WebKitGTK, AppKit and
  Win32 / COM / WebView2. No C or C++ wrapper library to build or ship.
- **Linux on Wayland and X11**: GTK client-side decorations, portal file dialogs (Flatpak, KDE), and a fix for the
  blank page WebKitGTK shows on X11 with the NVIDIA driver.
- **One binary**: the built page is embedded at compile time and served from the app's own origin, so localStorage
  and error details work like on the web.
- **Fast, typed bridge**: handlers with typed payloads, sync on the UI thread or async on worker threads, bytes
  without base64, progress and cancelling. 10 MB of bytes reach Crystal in 2–11 ms (benchmarks in
  [DESIGN.md](DESIGN.md)).
- **Custom title bars**: frameless windows keep native resizing, shadows and rounded corners; fixed-size widget
  windows and always-on-top windows too.
- **Multiple windows** with owners, each reopening where it was, on the display it was on (Wayland: size only).
  New windows open centered on their owner's display (Windows, macOS).
- **Hot reload against the real Crystal side** through the Vite plugin, or the page alone in a browser with a dev
  bridge.
- **Only what you expose**: dialogs and shell are opt-in plugins, only the app's own page may call Crystal, and the
  Vite plugin adds a Content-Security-Policy.

## Documentation

- [Getting started](guide/getting-started.md)
- Guides: [calling Crystal](guide/calling-crystal.md), [pushing to the page](guide/pushing-to-the-page.md),
  [multiple windows](guide/multiple-windows.md), [closing and quitting](guide/closing-and-quitting.md),
  [custom title bar](guide/custom-title-bar.md), [page defaults](guide/page-defaults.md),
  [dev workflow](guide/dev-workflow.md), [files and dialogs](guide/files-and-dialogs.md),
  [plugins](guide/plugins.md), [building and shipping](guide/building-and-shipping.md),
  [logs and debugging](guide/logs-and-debugging.md), [updating](guide/updating.md)
- Reference: [Crystal API](guide/reference/crystal-api.md), [JS API](guide/reference/js-api.md),
  [built-in handlers](guide/reference/built-in-handlers.md), [platforms](guide/reference/platforms.md),
  [wire format](guide/reference/wire-format.md)
- Working on radbas Desktop: [contributing](guide/contributing.md), [design](DESIGN.md)

The [docs index](guide/README.md) has one line on each page.
