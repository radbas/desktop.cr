/* eslint-disable vars-on-top -- `declare var` puts these on `window` */
import type { CallOptions } from './call.ts';

declare global {
  // set by the Crystal side (`WebView`), use `call()` instead
  // (a `var` so the dev bridge can stand in for it in the browser)
  var __call: (action: string, payload?: unknown, options?: CallOptions) => Promise<unknown>;

  // set by the Crystal side (`WebView`): true if large and binary calls go
  // over `fetch` (the embedded page) or shared buffers (WebView2), false if
  // every call is posted (a page from the dev server, except on Windows);
  // undefined on the dev server without the app
  var __radbasIpc: boolean | undefined;

  // set by the Crystal side (`App#run`): true in non-release builds, which
  // have the dev tools; undefined on the dev server
  var __debug: boolean | undefined;

  // set by the Crystal side (`App#run`): version of the radbas-desktop shard
  var __radbasDesktop: string | undefined;

  // set by the Crystal side (`App#open_window`): the window's label, use
  // `win.label` instead; undefined on the dev server
  var __radbasWindow: string | undefined;

  // set by topics.ts, receives `Api#publish`
  var __message: ((topic: string, data: unknown) => void) | undefined;
}

export {};
