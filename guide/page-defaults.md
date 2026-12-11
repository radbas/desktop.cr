# Page defaults

A web page in a desktop window should behave like an app, not a browser tab: no zoom, no navigating away, no browser
shortcuts. This guide covers `installDefaults`, links, and the Content-Security-Policy.

## `installDefaults`

Call it once at startup:

```ts
import { installDefaults } from '@radbas/desktop';
import { openUrl } from '@radbas/desktop/shell';

installDefaults({ openUrl });
```

It calls `forwardErrors()`, `disableZoom()`, `disableDrop()`, `interceptLinks(openUrl)` and
`enableWindowAttributes()`. Release builds also get
`disableHotkeys()` and `disableContextMenu()`; debug builds keep the hotkeys and the context menu for the dev tools.
Each one is also exported on its own:

| Function                | What it does                                                                     |
| ----------------------- | -------------------------------------------------------------------------------- |
| `forwardErrors()`       | writes uncaught errors, unhandled rejections and `console.error` to the [app log](logs-and-debugging.md). Stops after 100 messages |
| `disableZoom()`         | blocks page zoom: Ctrl / Cmd with + - 0, Ctrl + wheel, and pinch                 |
| `disableDrop()`         | stops dropped files and links from navigating                                    |
| `interceptLinks(open?)` | drops every navigation by a link and hands web and mail links to `open`           |
| `disableHotkeys()`      | blocks history navigation (Alt+Left / Right, the mouse back and forward buttons), reload, find and print |
| `disableContextMenu()`  | removes the right click menu                                                     |
| `enableWindowAttributes()` | `data-window-drag`, `data-window-minmax` and `data-window-resize` move, maximize and resize the window, see [Custom title bar](custom-title-bar.md#moving-the-window) |

The window also turns off the web view's own zoom in every build (WebView2 zoom and pinch, WebKitGTK touchpad
pinch).

## Links

Following a link would replace the app with that page, and that page would still have `__call`. So
`interceptLinks` drops every link navigation. Web and mail links go to the function you pass:

- With the shell plugin's `openUrl`, they open in the system browser or mail client. Register the plugin in the app:
  `app.use(Radbas::Desktop::Shell::Handler.new)`, see [Plugins](plugins.md).
- Without it, they go nowhere.

```ts
import { openUrl } from '@radbas/desktop/shell';

await openUrl('https://example.com'); // also on its own, e.g. for a button
```

`openUrl` only opens `http(s)` and `mailto` URLs. Other schemes are refused, because they could start programs.

## Content-Security-Policy

The Vite plugin adds a Content-Security-Policy to the built `index.html`:

```ts
// view/vite.config.ts
import { radbasDesktop } from '@radbas/desktop/vite';

export default defineConfig({ plugins: [radbasDesktop()] });
```

The build is otherwise Vite's own (code splitting, dynamic imports, assets as files, `public/`). The default policy
allows the page's own files (`'self'`, plus data and blob URLs for images, fonts and media) and nothing remote: no
remote scripts, styles, images or requests, and no inline scripts.

To loosen it, add or replace directives:

```ts
radbasDesktop({ csp: { 'img-src': "'self' data: blob: https:" } });
```

`connect-src` always keeps `'self'`, because large and binary calls use it. The dev server doesn't use the CSP.

## With RxJS

`forwardErrors()` logs errors that reach `console.error`. Set `config.onUnhandledError = console.error` so RxJS
errors arrive in the log with their details.

## See also

- [JS API: page defaults](reference/js-api.md#page-defaults)
- [JS API: `@radbas/desktop/vite`](reference/js-api.md#radbasdesktopvite)
