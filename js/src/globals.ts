/* eslint-disable vars-on-top -- `declare var` puts these on `window` */

declare global {
  // webview remote call, use `call()` instead
  // (a `var` so the dev bridge can stand in for it in the browser)
  var __call: (action: string, payload?: unknown, id?: number) => Promise<unknown>;

  // set by the Crystal side (`App#run`): true in non-release builds, which
  // have the dev tools; undefined on the dev server
  var __debug: boolean | undefined;

  // set by the Crystal side (`App#run`): version of the radbas-view shard
  var __radbasView: string | undefined;

  // set by api.ts, settles async calls
  var __settle: ((id: number, result: unknown) => void) | undefined;
  // set by bridge.ts, receives `Api#publish`
  var __message: ((topic: string, data: unknown) => void) | undefined;
}

export {};
