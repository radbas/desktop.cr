# My App

A [radbas Desktop](https://github.com/radbas/desktop.cr) app: a Crystal backend (`src/`) and a web page as UI (`view/`).

It starts out as a small sample, "Notes": a text / Markdown editor with a title bar, a folder sidebar, an outline
sidebar and a status bar, to see how the layout behaves when the window is resized. It opens and saves files with the
native file dialogs and reads, writes and lists them through the `fs/*` handlers in `src/main.cr`. New window
(Ctrl+Shift+N) opens another window with a note of its own (`windows.open()` in `view/src/state/notes.ts`); each asks
about unsaved changes before it closes. Widget (Ctrl+Shift+M) opens a small window with the note's counts that stays
on top of every window, has no native buttons and moves by a handle the page draws (`fixedSize` and `onTop` in
`view/src/state/widget.ts`). Replace it with your app.

| File                        | What                                                                       |
| --------------------------- | -------------------------------------------------------------------------- |
| `radbas-desktop.env`        | name, id and bundle id (the version is in `shard.yml`)                     |
| `src/main.cr`               | window options, your handlers for `call()` in the page (`fs/*` here)       |
| `src/assets/app.png`, `.ico` | icons (Linux and macOS, Windows exe)                                      |
| `view/`                     | the page: Vite, TypeScript, Mithril, `@radbas/desktop`                     |
| `view/src/state/`           | the sample's state: the open note and folder, sidebar sizes                |

## Setup

```sh
shards install                  # also puts bin/radbas-desktop in place
(cd view && pnpm install)
```

## Develop

```sh
(cd view && pnpm dev)           # the page in a browser, with a fake Crystal side
RADBAS_DESKTOP_DEV_URL=http://localhost:5173 crystal run src/main.cr   # the app on the dev server: real handlers, hot reload
(cd view && pnpm build) && crystal run src/main.cr   # the app with the embedded page, debug build with dev tools (F12)
```

The page is embedded at compile time, so build it at least once before `crystal run`, and again to see changes
without the dev server. On Windows (PowerShell): `$env:RADBAS_DESKTOP_DEV_URL = 'http://localhost:5173'`. Release
builds ignore `RADBAS_DESKTOP_DEV_URL`.

## Build

```sh
bin/radbas-desktop build           # Windows: bin\radbas-desktop.bat build
```

Gives `build/<id>` (+ `.desktop`, `.png`) on Linux, `build/<name>.app` on macOS and `build\<id>.exe` on Windows. See
the radbas Desktop guide ([Platforms](https://github.com/radbas/desktop.cr/blob/main/guide/reference/platforms.md)) for the platform requirements.
