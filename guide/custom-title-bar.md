# Custom title bar

With `frameless: true`, the native title bar is removed and the page draws its own. This guide shows what that
title bar has to do. The template's `Titlebar` component (`template/view/src/components/titlebar/`) is a complete
example.

## Turn it on

```crystal
app = Radbas::Desktop::App.new(info, page,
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

Mark the title bar with attributes, `installDefaults()` does the rest:

```html
<header class="titlebar" data-window-drag data-window-minmax>
  <span class="title">Notes</span>
</header>
```

| Attribute                  | What it does                                                                  |
| -------------------------- | ----------------------------------------------------------------------------- |
| `data-window-drag`         | moves the window once the pointer moves while the left button is pressed: `win.drag()` |
| `data-window-minmax`       | maximizes or restores the window on double click, not after a drag: `win.minmax()` |
| `data-window-resize="n"`   | resizes from that edge on press: `win.resize(edge)`                           |

They are independent: leave out `data-window-minmax` where a double click shouldn't maximize, a drag handle of a
small tool window, say. They act on presses on the element itself, not on its children, so buttons in the title bar
stay buttons. Make children that should drag too, like the title text, `pointer-events: none`.

Without `installDefaults()`, call `enableWindowAttributes()`. To build your own, call `win.drag()` once the pointer
moves while pressed; the OS then moves the window until the button is released. On Linux the page gets the
`pointerup` as soon as the drag starts, so two quick drags can end in a `dblclick`.

A drag also starts with the first press on a window that isn't focused: on macOS the web view takes that click
(`first_mouse:`, on by default), like on the other platforms. With `first_mouse: false` the first click on macOS only
focuses the window, see [platforms](reference/platforms.md#first-click).

## Resizing from the top on Windows

On Windows, only the top edge has no native resize. Put thin handles along it (not while maximized) with
`data-window-resize` set to `n`, `ne` or `nw`:

```html
<div class="resize-n" data-window-resize="n"></div>
```

## Buttons

`win.minimize()`, `win.minmax()` and `win.close()` are the window buttons. On macOS, hide your own buttons and leave
room for the traffic lights: `win.state()` and `onWindowState` give `platform`.

## Following the window state

The maximize button's icon depends on whether the window is maximized. `onWindowState` calls back now and whenever
that changes, including when the OS maximizes or restores the window (snapping, shortcuts):

```ts
import { onWindowState } from '@radbas/desktop';

const stop = onWindowState(s => maxButton.classList.toggle('restore', s.maximized));
```

The window doesn't push state changes. `onWindowState` fetches the state again after every page `resize`, which
every maximize and restore causes.

## A widget window

A small window that floats above everything, without native buttons, moved by a handle the page draws: add
`fixed_size:` and `on_top:` to `frameless:`.

```ts
import { windows } from '@radbas/desktop';

await windows.open('widget', {
  path: 'index.html#/widget',
  size: [240, 96],
  frameless: true,
  fixedSize: true, // no resizing or maximizing, and no native buttons
  onTop: true,     // above other apps' windows
});
```

```html
<div class="handle" data-window-drag></div>
```

Leave out `data-window-minmax` and any resize handles. A fixed-size window ignores `win.maximize()`,
`win.minmax()` and `win.resize()` anyway, and `size` is also its smallest size, whatever `min_size:` says. It comes
back where it was last time, at the size it asks for.

| Platform | Native buttons            | Resizing | On top                                         |
| -------- | ------------------------- | -------- | ---------------------------------------------- |
| Windows  | none                      | none     | yes                                            |
| Linux    | none                      | none     | X11 yes, Wayland no (no protocol for it)        |
| macOS    | none, the traffic lights are hidden | none | yes, also while another app is active |

Without buttons, the page closes the window: `win.close()`, on Escape say. The template's `Widget` component
(`template/view/src/components/widget/`) is a complete example. Use `owner:` instead of `on_top:` for a window that
belongs to another one and only stays above that, see [Owned windows](multiple-windows.md#owned-windows).

## The background color

`color:` sets the window and web view background, and on Windows 11 also the caption and border color. Keep it in
sync with the page background. On a resize or maximize, every web view (WebKitGTK, WKWebView, WebView2) briefly
shows its last frame at the old size and fills the rest with this color. It also fills the window until the first
frame is there.

## See also

- [Built-in handlers: `window`](reference/built-in-handlers.md#window)
- [Platforms: frameless windows](reference/platforms.md#frameless-windows)
