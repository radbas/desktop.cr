# Closing and quitting

How windows close, how the app quits, and how a page can stop either, for example to ask about unsaved changes.

## How a window closes

A window closes through:

- its close button, Alt+F4 or Cmd+W
- `win.close()` or `windows.close()` in the page
- `Window#close` or `Window#request_close` in Crystal

Its placement is saved first. Once it's gone, its async handlers can't talk to it any more.

## How the app quits

The app quits when its last window has closed, unless `on_all_closed` keeps it running (see
[Multiple windows](multiple-windows.md#running-without-windows)). It also quits when asked to: Cmd+Q, Dock "Quit",
`quit()` in the page, or `App#quit`. Quitting asks every window to close the way its close button does, and ends once
all of them have closed. `App#quit(force: true)` closes them without asking.

## Ask before closing

With `confirm_close: true` in `App.new` (or `confirmClose` for one window in `windows.open()`), closing asks the page
first. The page subscribes with `onCloseRequest` and closes its window with `win.close()` when it agrees:

```crystal
app = Radbas::Desktop::App.new(info, page, confirm_close: true)
```

```ts
import { onCloseRequest, win } from '@radbas/desktop';

onCloseRequest(() => {
  if (!dirty || confirm('Discard your changes?')) {
    win.close();
  }
});
```

This covers the close button, Alt+F4, Cmd+W and quitting. `win.close()` and `Window#close` never ask.

- `onCloseRequest` tells the app at once that the page is asking.
- A page that doesn't answer within 2 seconds (because it hangs, or never subscribed) is closed anyway, so a broken
  page can't keep its window open.
- A page that keeps its window open stops a quit. The next window to open forgets the quit.
- When quitting, windows that don't ask close only after every window that asks has closed, so a stopped quit leaves
  them open too.

## When a page crashes

A web view runs the page in a process of its own, which can crash. The page is reloaded once. If it crashes again
within 10 seconds, the app logs it, shows an error and closes that window without asking its page. The other windows
stay open. See [DESIGN.md](../DESIGN.md#crashes).

## See also

- [JS API: windows](reference/js-api.md#this-window-win)
- [Built-in handlers: `app/quit`](reference/built-in-handlers.md#window-appquit)
