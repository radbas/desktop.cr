/* eslint-disable no-var, vars-on-top -- `declare var` puts these on `window` */

// webview remote call, use `call()` from lib/api instead
declare function __call(action: string, payload?: unknown, id?: number): Promise<unknown>;

// set by lib/api, settles async calls
declare var __settle: ((id: number, result: unknown) => void) | undefined;
// set by lib/bridge, receives `AppApi#publish`
declare var __message: ((topic: string, data: unknown) => void) | undefined;
