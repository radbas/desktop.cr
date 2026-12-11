# JS API

Everything the `@radbas/desktop` npm package exports. It has no dependencies. The doc comments in `js/src/` have the
details.

| Entry point                  | What                                                         |
| ---------------------------- | ------------------------------------------------------------ |
| `@radbas/desktop`            | calls, topics, windows, page defaults, log                   |
| `@radbas/desktop/dialog`     | the [dialog plugin](../files-and-dialogs.md)'s wrapper |
| `@radbas/desktop/shell`      | the shell plugin's wrapper                                   |
| `@radbas/desktop/dev-bridge` | a stand-in for the Crystal side in a normal browser, see [Dev workflow](../dev-workflow.md) |
| `@radbas/desktop/vite`       | the Vite plugin                                              |

## `@radbas/desktop`

### Calls

| Export                                            | What                                                                   |
| ------------------------------------------------- | ---------------------------------------------------------------------- |
| `call<R, M>(action, payload?, { onMessage?, signal? })` | calls the handler `action`, resolves to its result. An `ArrayBuffer` or typed array goes as raw bytes; a `Bytes` result resolves to an `ArrayBuffer` |
| `ApiError`                                        | what `call` rejects with when the handler failed. An aborted call rejects with `signal.reason` (an `AbortError` by default) |
| `type Binary`                                     | `ArrayBuffer \| ArrayBufferView`                                       |
| `type CallOptions<M>`                             | `onMessage(data: M)` gets what the handler sends with `call.emit`; aborting `signal` sets `call.cancelled?` |

### Topics

| Export                                 | What                                                                        |
| -------------------------------------- | --------------------------------------------------------------------------- |
| `onTopic<T>(topic, listener)`          | `listener(data)` for every publish of `topic` to this window. Returns the unsubscribe function |
| `onAnyTopic(listener)`                 | `listener(topic, data)` for every publish to this window. Returns the unsubscribe function |
| `publish(topic, data?)`                | `onTopic(topic)` in every window's page, this one included                  |
| `publishTo(label, topic, data?)`       | `onTopic(topic)` in the page of window `label`                              |

### This window: `win`

| Member                        | What                                                                 |
| ----------------------------- | -------------------------------------------------------------------- |
| `win.label`                   | the window's label, `'main'` for the one the app opens first         |
| `win.drag()`                  | start moving the window, call once the mouse moves while pressed, see [Custom title bar](../custom-title-bar.md#moving-the-window) |
| `win.resize(edge)`            | start resizing from an `Edge` (`'n' 's' 'e' 'w' 'ne' 'nw' 'se' 'sw'`), call while pressed |
| `win.minmax()`                | toggle maximized                                                     |
| `win.minimize()`, `win.maximize()`, `win.restore()` |                                                |
| `win.close()`                 | close this window without asking; the app quits once the last one closed |
| `win.state()`                 | `WindowState`: `{ frameless, maximized, platform }`, `platform` one of `'windows' 'macos' 'linux'` |

| Export                       | What                                                                           |
| ---------------------------- | ------------------------------------------------------------------------------ |
| `onWindowState(listener)`    | `listener(state)` now and whenever maximized / frameless changes, OS snapping and shortcuts included. Returns the unsubscribe function |
| `onCloseRequest(handler)`    | with `confirm_close`, closing this window calls `handler` instead; close with `win.close()`. Returns the unsubscribe function |

### All windows: `windows`

| Member                           | What                                                                     |
| -------------------------------- | ------------------------------------------------------------------------ |
| `windows.open(label, options?)`  | opens a window, or focuses the open one with that label; resolves to the label |
| `windows.close(label?)`          | asks the window to close like its close button does; no label: closes this one |
| `windows.focus(label?)`          | brings it to the front                                                   |
| `windows.list()`                 | `WindowInfo[]`: `{ label, title, focused, owner }`, in the order they opened |

`OpenWindowOptions`, all optional, default to the options of `App.new`:

| Option         | What                                                                    |
| -------------- | ----------------------------------------------------------------------- |
| `path`         | of the page: `index.html` (default), `index.html#/settings`, `settings.html` |
| `title`        | the app's name by default                                               |
| `size`         | `[width, height]` of the page, CSS pixels                               |
| `minSize`      | `[width, height]`                                                       |
| `frameless`    | boolean                                                                 |
| `fixedSize`    | boolean: can't be resized or maximized, nor made smaller than `size`; frameless, no native buttons |
| `onTop`        | boolean: stays above other apps' windows (not on Wayland)               |
| `firstMouse`   | boolean: the first click on the unfocused window also reaches the page (default; macOS only) |
| `color`        | `[r, g, b]`                                                             |
| `owner`        | a label, or `true` for the calling window: stays above it, closes with it |
| `confirmClose` | boolean, see `onCloseRequest`                                           |

| Export                     | What                                                                          |
| -------------------------- | ----------------------------------------------------------------------------- |
| `onWindowEvent(listener)`  | `listener({ kind, label })` when a window opened, closed or got focused, `kind` one of `'opened' 'closed' 'focused'`. Returns the unsubscribe function |
| `quit()`                   | asks every window to close, see [Closing and quitting](../closing-and-quitting.md) |

### Page defaults

See [Page defaults](../page-defaults.md) for what each one does.

| Export                           | What                                                                  |
| -------------------------------- | --------------------------------------------------------------------- |
| `installDefaults({ openUrl? })`  | all of the below; `disableHotkeys` and `disableContextMenu` in release builds only |
| `forwardErrors()`                | uncaught errors, unhandled rejections and `console.error` to the app log |
| `disableZoom()`                  | no page zoom                                                          |
| `disableDrop()`                  | dropped files and links don't navigate                                |
| `interceptLinks(open?)`          | links don't navigate; web and mail links go to `open`                 |
| `disableHotkeys()`               | no history navigation, reload, find or print                          |
| `disableContextMenu()`           | no right click menu                                                   |
| `enableWindowAttributes()`       | `data-window-drag`, `data-window-minmax` and `data-window-resize="<edge>"` move, maximize and resize the window, see [Custom title bar](../custom-title-bar.md#moving-the-window) |

### Other

| Export                   | What                                                                         |
| ------------------------ | ---------------------------------------------------------------------------- |
| `log(level, message)`    | writes to the app log, `level` one of `'debug' 'info' 'warn' 'error'`. Never rejects |
| `VERSION`                | the package's version. It warns (console and app log) when the shard's differs |

## `@radbas/desktop/dialog`

Needs the dialog plugin in the app (`app.use(Radbas::Desktop::Dialog::Handler.new)`).

| Export                     | What                                                                     |
| -------------------------- | ------------------------------------------------------------------------ |
| `dialog.open(options?)`    | `string[] \| null`: the chosen files or folders, null when cancelled     |
| `dialog.save(options?)`    | `string \| null`: the chosen path, null when cancelled; asks before overwriting |

Options: `title`, `defaultPath`, `filters: [{ name, extensions }]`, and for `open` only `multiple` and `directory`.
See [`dialog/open`, `dialog/save`](built-in-handlers.md#dialogopen-dialogsave).

## `@radbas/desktop/shell`

Needs the shell plugin in the app (`app.use(Radbas::Desktop::Shell::Handler.new)`).

| Export          | What                                                                    |
| --------------- | ----------------------------------------------------------------------- |
| `openUrl(url)`  | opens an `http(s)` or `mailto` URL in the system browser / mail client. Other schemes are refused |

## `@radbas/desktop/dev-bridge`

No exports. Importing it defines `__call` with the `window` handlers when the page runs in a normal browser, and
does nothing in the app. Import it first and only in dev builds:

```ts
if (import.meta.env.DEV) {
  await import('@radbas/desktop/dev-bridge');
}
```

## `@radbas/desktop/vite`

```ts
import { radbasDesktop } from '@radbas/desktop/vite';
export default defineConfig({ plugins: [radbasDesktop()] });
```

`radbasDesktop(options?)` adds a Content-Security-Policy to the built `index.html`. Options:

| Option | What                                                                                                  |
| ------ | ----------------------------------------------------------------------------------------------------- |
| `csp`  | directives to add or replace, e.g. `{ 'img-src': "'self' data: blob: https:" }`. `connect-src` always keeps `'self'` |

The default CSP allows the page's own files (`'self'`, plus data and blob URLs for images, fonts and media) and nothing
remote. See [Page defaults](../page-defaults.md#content-security-policy).
