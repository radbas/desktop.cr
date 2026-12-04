# Custom title bar

With `frameless: true`, the native title bar is removed and the page draws its own. This guide shows what that
title bar has to do. The template's `Titlebar` component (`template/view/src/components/titlebar/`) is a complete
example.

## Turn it on

```crystal
app = RadbasView::App.new(info, page,
  frameless: true,
  color: {46_u8, 52_u8, 64_u8}, # the page's background
)
```

What's left of the native frame differs per platform:

| Platform | Title bar                                                     | Resizing                                              |
| -------- | ------------------------------------------------------------- | ----------------------------------------------------- |
| Windows  | removed                                                       | native on the left, right and bottom; the top is up to the page |
| Linux    | removed; the GTK shadow and rounded corners stay              | native                                                |
| macOS    | transparent, the traffic lights stay                          | native                                                |

## Moving the window

Call `win.drag()` once the mouse moves while the button is pressed on the title bar. The OS then takes over and
moves the window until the button is released.

```ts
import { win } from '@radbas/view';

let dragged = false;
titlebar.addEventListener('pointerdown', (e) => {
  dragged = false;
  if (e.target !== titlebar || e.button !== 0) {
    return;
  }
  const listeners = new AbortController();
  window.addEventListener('pointermove', () => {
    listeners.abort();
    dragged = true;
    win.drag();
  }, { signal: listeners.signal });
  window.addEventListener('pointerup', () => listeners.abort(), { signal: listeners.signal });
});
titlebar.addEventListener('dblclick', () => dragged || win.minmax());
```

On Linux, the page gets `pointerup` as soon as the drag starts, so two quick drags can end in a `dblclick`. `dragged` keeps
those from maximizing the window.

## Resizing from the top on Windows

On Windows, only the top edge has no native resize. Put thin handles along it (not while maximized) and call
`win.resize(edge)` on `pointerdown`, with `'n'`, `'ne'` or `'nw'`:

```ts
handle.addEventListener('pointerdown', e => e.button === 0 && win.resize('n'));
```

## Buttons

`win.minimize()`, `win.minmax()` and `win.close()` are the window buttons. On macOS, hide your own buttons and leave
room for the traffic lights: `win.state()` and `onWindowState` give `platform`.

## Following the window state

The maximize button's icon depends on whether the window is maximized. `onWindowState` calls back now and whenever
that changes, including when the OS maximizes or restores the window (snapping, shortcuts):

```ts
import { onWindowState } from '@radbas/view';

const stop = onWindowState(s => maxButton.classList.toggle('restore', s.maximized));
```

The window doesn't push state changes. `onWindowState` fetches the state again after every page `resize`, which
every maximize and restore causes.

## The background color

`color:` sets the window and web view background, and on Windows 11 also the caption and border color. Keep it in
sync with the page background. On a resize or maximize, every web view (WebKitGTK, WKWebView, WebView2) briefly
shows its last frame at the old size and fills the rest with this color. It also fills the window until the first
frame is there.

## See also

- [Built-in handlers: `window`](reference/built-in-handlers.md#window)
- [Platforms: frameless windows](reference/platforms.md#frameless-windows)
