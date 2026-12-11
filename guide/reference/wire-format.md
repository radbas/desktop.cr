# Wire format

How the page and the Crystal side talk. `@radbas/desktop` wraps all of this; an app only needs it to debug the bridge
or to talk to it without the package. The reasons behind it are in [DESIGN.md](../../DESIGN.md#the-bridge).

## Calls

`__call(action, payload, { onMessage, signal })` resolves to the result. If the handler failed, it rejects with
`{ error: true, message }`, whatever the handler mode. A result that only looks like an error still resolves. The
shard defines `__call` before any page script runs.

Each call has an id. Ids start at a random offset on every page load, so a late reply to a call from before a reload
is ignored.

A call goes one of three ways, chosen per call:

- **posted**: `{ id, action, payload }` as a string (a web view message), answered with `__reply(id, result, kind)`
  once the handler is done. Kind 3 rejects with the handler's error.
- **`fetch`** (Linux, macOS): `POST <origin>/__ipc/<id>/<action>` with the payload as the body (`application/json`,
  or `application/octet-stream` for bytes), answered with the response (status 500 for an error).
- **shared buffers** (Windows, where `fetch` is slow for large bodies): the page posts
  `__send <id> <binary> <size> <action>`, gets a WebView2 shared buffer for the body, fills it and posts
  `__filled <id>`. The result comes in a buffer of its own (`sharedbufferreceived`, with the status in its
  `additionalData`), and a binary result keeps it as its `ArrayBuffer`.

Small JSON payloads are posted. Bytes, and JSON from 64 KB on, go the third way the page has, `fetch` or shared
buffers. Those are faster for large calls and much faster for bytes (no base64). When a posted call's handler returns
bytes or JSON from 64 KB on, the page gets a number back and fetches the result the same way (`__result`).

A page from elsewhere (`RADBAS_DESKTOP_DEV_URL`) posts every call, with bytes as base64. The exception is Windows, where
shared buffers work for it too. `window.__radbasIpc` tells whether the page has the third way.

## Messages and batches

- `__message(topic, data)` is called for every publish (`App#publish`, `Window#publish`, `window/publish`).
- `call.emit` calls `__channel(id, data)`.
- Aborting a call's `signal` posts `{ cancel: id }`.

Replies to posted calls, messages and channel data go out in the order they were sent. They are batched into one
script per event loop iteration, which ends with `__batch(n)`. A `fetch` or shared buffer reply names the batch
holding the handler's messages (`X-Radbas-Batch`), and the call settles once the page has seen that batch. Either
way, what a handler published or emitted arrives before its result.

Values from 1 KB on go as `JSON.parse('...')`, because the web view parses that much faster than a large JS literal.

## Globals

| Global                   | What                                                  |
| ------------------------ | ----------------------------------------------------- |
| `window.__debug`         | true in debug builds                                  |
| `window.__radbasDesktop` | the shard's version                                   |
| `window.__radbasWindow`  | the window's label                                    |
| `window.__radbasIpc`     | whether the page can use `fetch` or shared buffers    |

`@radbas/desktop` warns (console and app log) when its own version differs from `window.__radbasDesktop`.
