# Logs and debugging

Where the app writes its log, what goes into it, and how to find out what a page is doing.

## The app log

`app.log` in the [state folder](reference/platforms.md#state-folder) (`App#state_dir`) collects:

- Crystal `Log` output: the app's own (`Log.info { ... }`) and the shard's
- page errors, with `forwardErrors()` (part of `installDefaults`): uncaught errors, unhandled rejections and
  `console.error`, at most 100 per run
- `log(level, message)` from the page, cut to 8000 characters

It also goes to stderr, except in Windows release builds. On start, `app.log` is moved to `app.log.1` once it's over
1 MB; the size is only checked then.

Debug builds log at debug level, including how long each window took to appear.

## From the page

```ts
import { log } from '@radbas/desktop';

log('info', 'hello'); // never rejects
```

## Dev tools

Debug builds have the web view's dev tools: F12, or right click → Inspect. `installDefaults` keeps the hotkeys and
the context menu there. See [Dev workflow](dev-workflow.md#debug-builds).

## Handler errors

An `ApiError` goes to the page only. Any other exception in a handler is logged with its backtrace and passed on with
its message. See [Calling Crystal](calling-crystal.md#errors).

## When startup fails

If `App#run` fails to start (no WebView2 Runtime, a missing library), the error is logged and shown in a native
dialog, and the process exits with 1.

## Window placement

The files `window` and `window-<label>` in the state folder hold each window's size, position and maximized state.
Delete them to reset the placement.

## See also

- [Platforms: state folder](reference/platforms.md#state-folder)
