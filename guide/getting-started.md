# Getting started

From the template to a running app and a release build. You need Crystal >= 1.22, pnpm, and the build prerequisites
of your platform (see [Building and shipping](building-and-shipping.md#prerequisites)).

## 1. Copy the template

`template/` in this repo is a complete starter app: a Mithril page with its own title bar, and a few handlers for
reading and writing files.

```sh
git archive HEAD template | tar x --strip-components=1 -C my-app
```

An app only contains its own code:

| File                         | What                                                                  |
| ---------------------------- | --------------------------------------------------------------------- |
| `radbas-desktop.env`         | name, id and bundle id (the version is in `shard.yml`)                |
| `shard.yml`                  | the app's name and version, the `radbas-desktop` dependency           |
| `src/main.cr`                | window options and your handlers                                      |
| `src/assets/app.png`, `.ico` | icons (Linux and macOS, Windows exe)                                  |
| `view/`                      | the page: Vite, TypeScript, `@radbas/desktop`                         |

## 2. Point it at the released framework

The template uses the repo it lives in. Switch both halves to the release:

- `shard.yml`: replace `path: ..` with `github: radbas/desktop.cr` and `version: ~> 0.2.0`.
- `view/package.json`: replace `"@radbas/desktop": "workspace:^"` with `"^0.2.0"`.

The shard and the npm package always share the same version, see [Updating](updating.md).

## 3. Name it

- In `radbas-desktop.env`, set `NAME`, `ID` and `BUNDLE_ID` (see [the env file](reference/crystal-api.md#radbasdesktopapp_infopath--radbas-desktopenv)).
- In `shard.yml`, set `name`.
- Replace the icons in `src/assets/`. A 1024px source works best for the macOS bundle.

## 4. Install and run

```sh
shards install                 # also puts bin/radbas-desktop in place
(cd view && pnpm install && pnpm build)
crystal run src/main.cr        # debug build: dev tools (F12), debug log
```

The page is embedded at compile time, so it has to be built before `crystal run`. Rebuild it to see changes, or use
the dev server: see [Dev workflow](dev-workflow.md).

Commit `shard.lock` and `view/pnpm-lock.yaml`.

## 5. Read `src/main.cr`

```crystal
require "radbas-desktop"

app = Radbas::Desktop::App.new(
  Radbas::Desktop.app_info("../radbas-desktop.env"),   # name, id, bundle id; version from shard.yml
  Radbas::Desktop.embed_page("../view/dist"),       # every file of the built page, at compile time
  size: {800, 600}, min_size: {640, 480},
  frameless: true,                             # the page draws its own title bar
  color: {46_u8, 52_u8, 64_u8},                # window background, match the page
  icon: {{ read_file("#{__DIR__}/assets/app.png") }}.to_slice,
)

app.handle("greet", String) { |name| "hello #{name}" }
app.on_start { |window| ... }  # UI thread, once the main window exists
app.run                        # blocks until the app quits
```

The paths given to `app_info` and `embed_page` are relative to the calling file.

`App#run` sets up logging and opens the main window, labelled `main`. It restores the window's last placement and
loads the page. The window appears once the page has loaded (its `load` event and the fonts it uses), so the first
frame already shows the rendered page. If the page doesn't load within 3 seconds, the window appears anyway.

All options are listed in the [Crystal API](reference/crystal-api.md#appnewinfo-page-options).

## 6. Call it from the page

```ts
import { call, installDefaults } from '@radbas/desktop';

installDefaults(); // once at startup, see Page defaults
const greeting = await call<string>('greet', 'you'); // 'hello you'
```

## 7. Build a release

```sh
bin/radbas-desktop build          # Windows: bin\radbas-desktop.bat build
```

This gives `build/<id>` (plus `.desktop` and `.png`) on Linux, `build/<name>.app` on macOS and `build\<id>.exe` on
Windows. See [Building and shipping](building-and-shipping.md).

## Next

- [Calling Crystal from the page](calling-crystal.md)
- [Pushing data to the page](pushing-to-the-page.md)
- [Custom title bar](custom-title-bar.md)
- All guides: [docs index](README.md)
