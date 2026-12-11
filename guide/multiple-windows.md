# Multiple windows

How to open more windows, from Crystal or from the page, and how to keep track of them.

## Labels

A window has a label. The label identifies the window while it's open and names the file its placement is kept in,
so a window with the same label opens where it was last time. The first time, it opens centered on the display of
its owner, or of the focused window (on Linux the window manager places it). `run` opens `main`. Labels may contain letters,
digits, `_` and `-`.

Opening a label that is open already brings that window to the front instead.

## Open a window

From Crystal, `App#open_window` must run on the UI thread: in `on_start`, a sync handler, or `app.dispatch { }`.

```crystal
app.handle("settings", Nil) do |_, call|
  app.open_window("settings", path: "index.html#/settings", size: {480, 360}, owner: call.window).label
end
```

From the page:

```ts
import { windows } from '@radbas/desktop';

await windows.open('settings', { path: 'index.html#/settings', size: [480, 360], owner: true });
```

Both return once the window exists. It appears once its page has loaded.

Options default to those of `App.new`; `title` defaults to the app's name. The full list is in the
[Crystal API](reference/crystal-api.md#methods) and [JS API](reference/js-api.md#all-windows-windows).

## Which page a window shows

Every window shows the embedded page. `path:` (default `index.html`) picks where to start:

- a hash route of a single-page app: `index.html#/settings`
- another page of a Vite multi-page build: `settings.html`

With `RADBAS_DESKTOP_DEV_URL` set, the path is resolved against the dev server instead.

In the page, `win.label` tells which window it's in.

## Owned windows

An `owner:` window keeps this one above it. Closing the owner closes the owned window first, without asking its page.
On Windows the owned window is also minimized with its owner, and on macOS it moves with it. In the page,
`owner: true` means the calling window.

Owned windows suit dialogs and tool windows that belong to one window. A widget that stays above every window and
where it was put wants `on_top:` instead, see [A widget window](custom-title-bar.md#a-widget-window).

## Find and control windows

```crystal
app.window("settings").try &.focus
app.windows.each(&.request_close)
```

```ts
await windows.list();            // [{ label, title, focused, owner }]
await windows.focus('settings');
await windows.close('settings'); // like its close button
```

`Window#close` closes without asking. `#request_close` asks like the close button does, so with `confirm_close` the
page decides. `#focus` brings the window to the front. All three are thread safe.

## Window events

```crystal
app.on_window_open { |window| Log.info { "#{window.label} opened" } }  # before its page loads
app.on_window_close { |label| Log.info { "#{label} closed" } }
```

```ts
import { onWindowEvent } from '@radbas/desktop';

onWindowEvent(e => console.log(e.kind, e.label)); // 'opened' | 'closed' | 'focused'
```

## Talking between windows

Use topics: `window.publish` in Crystal, or `publishTo(label, topic, data)` in the page. See
[Pushing data to the page](pushing-to-the-page.md).

## Running without windows

Closing the last window quits the app. With `on_all_closed`, the app keeps running without a window until
`app.quit`. On macOS, clicking the Dock icon then opens `main` again.

```crystal
app.on_all_closed { }  # keep running
```

## See also

- [Closing and quitting](closing-and-quitting.md)
- The template's "New window" (Ctrl+Shift+N) in `template/view/src/state/notes.ts`
