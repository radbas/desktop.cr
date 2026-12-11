# Built-in handlers

The handlers every app has, and those of the shipped plugins. `@radbas/desktop` wraps all of them; call them directly
with `call(action, payload)` only for something the wrappers don't cover. An app can't register a handler under any
of these names: `handle` raises `ArgumentError`.

## `window`

Controls the window that called (`win` in `@radbas/desktop`). The payload is one of:

| Payload         | Description                                                    |
| --------------- | -------------------------------------------------------------- |
| `drag`          | start moving the window, call once the mouse moves while pressed |
| `resize:<edge>` | start resizing, `<edge>` is `n s e w ne nw se sw`; nothing on a `fixedSize` window |
| `minmax`        | toggle maximized, nothing on a `fixedSize` window              |
| `minimize`      |                                                                |
| `maximize`      | nothing on a `fixedSize` window                                |
| `restore`       |                                                                |
| `close`         | close the window, no question asked (the last one quits)       |
| `state`         | `{ frameless, maximized, platform }`                           |

The window doesn't push state changes. `onWindowState` asks for `state` again after every page `resize`, which every
maximize and restore causes, including the ones the OS does.

## `window/*`, `app/quit`

| Action           | Payload                                                     | Result                     |
| ---------------- | ----------------------------------------------------------- | -------------------------- |
| `window/open`    | `{ label, path?, title?, size?, minSize?, frameless?, fixedSize?, onTop?, firstMouse?, color?, owner?, confirmClose? }`, `owner` a label or `true` (the caller) | `{ label }` |
| `window/close`   | a label, or null for the caller. Another window is asked like with its close button; the caller closes | null |
| `window/focus`   | a label, or null for the caller                             | null                       |
| `window/list`    | none                                                        | `[{ label, title, focused, owner }]`, in the order they opened |
| `window/publish` | `{ to?, topic, data }`: `__message(topic, data)` in window `to`, or in every window | null |
| `app/quit`       | none: asks every window to close, see [Closing and quitting](../closing-and-quitting.md) | null |

An unknown label or an invalid option is an `ApiError`.

The app publishes these topics with `{ label }` to every window (`onWindowEvent()`):

| Topic            | When                                       |
| ---------------- | ------------------------------------------ |
| `window/opened`  | a window opened                            |
| `window/closed`  | a window closed                            |
| `window/focused` | a window became the focused one            |
| `window/close`   | to one window: its close was requested and it has `confirm_close` (`onCloseRequest()`) |

`window/close_seen` is internal: `onCloseRequest` uses it to tell the app that the page is handling the request.

## `log`

The payload is `{ level, message }`, `level` one of `debug info warn error`. Writes to the app log (`log()`).
Messages are cut to 8000 characters.

## `dialog/open`, `dialog/save`

Dialog plugin (`Radbas::Desktop::Dialog::Handler`), wrapped by `dialog.open()` and `dialog.save()`. Native file dialogs,
modal to the window that called. Only one can be open in the whole app; a second one is an `ApiError`.

The payload is optional, and so is each field:

| Field         | What                                                                                  |
| ------------- | ------------------------------------------------------------------------------------- |
| `title`       | dialog title                                                                          |
| `defaultPath` | a directory to start in, or a file: start in its directory (`save` suggests its name). `~` is expanded |
| `filters`     | `[{ name, extensions }]`. Extensions may start with a dot and otherwise only contain letters, digits, `_`, `+` and `-` |
| `multiple`    | `open` only: allow choosing several                                                   |
| `directory`   | `open` only: choose folders instead of files                                          |

`save` rejects `multiple` and `directory`.

| Action        | Result                                                          |
| ------------- | --------------------------------------------------------------- |
| `dialog/open` | the absolute paths, null when cancelled                         |
| `dialog/save` | the absolute path, null when cancelled. Asks before overwriting |

## `shell/open_url`

Shell plugin (`Radbas::Desktop::Shell::Handler`), wrapped by `openUrl()`. The payload is an `http(s)` or `mailto` URL,
opened in the system browser or mail client. Other schemes are refused.
