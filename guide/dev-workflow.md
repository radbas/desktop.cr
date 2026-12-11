# Dev workflow

There are three ways to run the app while working on it. Which one fits depends on whether you need the Crystal side
and hot reload.

| How                                  | Crystal side       | Hot reload | Use for                          |
| ------------------------------------ | ------------------ | ---------- | -------------------------------- |
| `pnpm dev` in a browser              | faked (dev bridge) | yes        | layout and styling               |
| the app on the dev server            | real               | yes        | most work                        |
| `crystal run` with the embedded page | real               | no         | checking what you'll ship        |

## The page in a browser

`pnpm dev` runs the page in a normal browser. There is no Crystal side there, so `@radbas/desktop/dev-bridge` stands in
for `__call` with the `window` handlers. Maximize and restore are faked, `publish` reaches this page, and opening a
window fails. Import it first, and only in dev builds:

```ts
// view/src/main.ts
if (import.meta.env.DEV) {
  await import('@radbas/desktop/dev-bridge');
}
```

Your own handlers don't exist there, so calls to them reject.

## The app on the dev server

To use the real handlers with hot reload, point the app's window at the dev server. Debug builds load the page from
`RADBAS_DESKTOP_DEV_URL` instead of the embedded one. The dev bridge sees the real `__call` and stays out of the way.

```sh
(cd view && pnpm dev)                                             # terminal 1
RADBAS_DESKTOP_DEV_URL=http://localhost:5173 crystal run src/main.cr # terminal 2
```

On Windows (PowerShell): `$env:RADBAS_DESKTOP_DEV_URL = 'http://localhost:5173'; crystal run src\main.cr`.

- `embed_page` still needs a built page at compile time, so run `pnpm build` once first.
- Only pages from that URL's origin can call Crystal.
- Release builds ignore `RADBAS_DESKTOP_DEV_URL`.
- Calls with bytes go as base64 there (except on Windows), so they are slower than in the built app.

## The app with the embedded page

```sh
(cd view && pnpm build) && crystal run src/main.cr
```

`crystal run` embeds `view/dist`, so rebuild the page after changing it.

## Debug builds

Builds without `--release` (`crystal run`, `crystal build`) are debug builds. `debug:` of `App.new` defaults to that:

- dev tools: F12, or right click → Inspect
- debug logging in the [app log](logs-and-debugging.md)
- `installDefaults` keeps the browser hotkeys and the context menu
- `window.__debug` is true in the page

Pass `debug: false` to `App.new` to see a debug build behave like a release.

## See also

- [Logs and debugging](logs-and-debugging.md)
- [Building and shipping](building-and-shipping.md)
