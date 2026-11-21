/* eslint-disable no-var -- `declare var` puts these on `window` */

// webview remote call, use `call()` from lib/api instead
// (a `var` so lib/dev-bridge can stand in for it in the browser)
declare var __call: (action: string, payload?: unknown, id?: number) => Promise<unknown>;

// set by the Crystal side (`view.init`): true in non-release builds, which
// have the dev tools; undefined on the dev server
declare var __debug: boolean | undefined;

// set by lib/api, settles async calls
declare var __settle: ((id: number, result: unknown) => void) | undefined;
// set by lib/bridge, receives `AppApi#publish`
declare var __message: ((topic: string, data: unknown) => void) | undefined;
