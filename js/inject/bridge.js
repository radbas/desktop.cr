// The page's side of the JS bridge. The shard injects it before any page
// script (`WebView.bridge` in src/radbas-desktop/web_view.cr, which also
// describes it): this function, called with
// - `post`: sends a string to Crystal
// - `config.origin`: the app's origin, null if calls can't use `fetch`
// - `config.shared`: calls go through WebView2 shared buffers instead
// - the names and sizes both sides share (`WebView::IPC_PATH`, ...)
/* global chrome -- WebView2's, only used with `shared` */
// eslint-disable-next-line no-unused-expressions -- `WebView.bridge` calls it
(post, config) => {
  const { origin, shared, ipcPath, largeCall, resultAction, ready, page, sharedSend, sharedFilled } = config;
  const ipc = origin !== null && location.href.startsWith(origin) ? `${origin}${ipcPath}` : null;

  const isBytes = value => value instanceof ArrayBuffer || ArrayBuffer.isView(value);
  const asBytes = value => (ArrayBuffer.isView(value)
    ? new Uint8Array(value.buffer, value.byteOffset, value.byteLength)
    : new Uint8Array(value));
  const toBase64 = (bytes) => {
    let text = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    }
    return btoa(text);
  };
  const fromBase64 = (text) => {
    const raw = atob(text);
    const bytes = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) {
      bytes[i] = raw.charCodeAt(i);
    }
    return bytes.buffer;
  };

  let batch = 0;
  const waiting = new Set();
  window.__batch = (n) => {
    batch = n;
    for (const wait of waiting) {
      if (wait.n <= n) {
        waiting.delete(wait);
        wait.resolve();
      }
    }
  };
  const seen = n => (n <= batch ? null : new Promise(resolve => waiting.add({ n, resolve })));

  const pending = new Map();
  const channels = new Map();
  // a reply still on its way from before a reload can't settle a call
  // of the new page
  let next = Math.floor(Math.random() * 2 ** 40);

  // a handler's error is `{ error: true, message }` (JSON), anything
  // else that failed is text
  const settle = (status, result) => {
    if (status >= 400) {
      throw typeof result === 'string' ? new Error(result) : result;
    }
    return result;
  };

  const viaFetch = async (id, action, body, binary) => {
    const response = await fetch(`${ipc}${id}/${encodeURIComponent(action)}`, {
      method: 'POST',
      headers: { 'Content-Type': binary ? 'application/octet-stream' : 'application/json' },
      body,
    });
    const type = response.headers.get('Content-Type');
    const result = type === 'application/octet-stream'
      ? await response.arrayBuffer()
      : type === 'application/json' ? await response.json() : await response.text();
    await seen(Number(response.headers.get('X-Radbas-Batch')));
    return settle(response.status, result);
  };

  // shared buffers: the bodies waiting for their buffer and the calls
  // waiting for their result, by id
  const uploads = new Map();
  const results = new Map();
  if (shared) {
    chrome.webview.addEventListener('sharedbufferreceived', (event) => {
      const data = event.additionalData;
      const buffer = event.getBuffer();
      if (data.upload !== undefined) {
        const body = uploads.get(data.upload);
        if (body) {
          uploads.delete(data.upload);
          new Uint8Array(buffer).set(body);
          post(`${sharedFilled} ${data.upload}`);
        }
        chrome.webview.releaseBuffer(buffer);
        return;
      }
      const resolve = results.get(data.result);
      results.delete(data.result);
      if (resolve) {
        resolve({ buffer, data });
      }
      else {
        chrome.webview.releaseBuffer(buffer);
      }
    });
  }
  const decoder = new TextDecoder();
  const encoder = new TextEncoder();

  const viaShared = async (id, action, body, binary) => {
    const bytes = binary ? asBytes(body) : encoder.encode(body);
    if (bytes.length > 0) {
      uploads.set(id, bytes);
    }
    const received = new Promise(resolve => results.set(id, resolve));
    post(`${sharedSend} ${id} ${binary ? 1 : 0} ${bytes.length} ${action}`);
    const { buffer, data } = await received;
    let result;
    if (data.type !== 'application/octet-stream') {
      try {
        const text = decoder.decode(new Uint8Array(buffer, 0, data.size));
        result = data.type === 'application/json' ? JSON.parse(text) : text;
      }
      finally {
        chrome.webview.releaseBuffer(buffer);
      }
    }
    else if (data.size === 0) {
      // a buffer has at least one byte
      chrome.webview.releaseBuffer(buffer);
      result = new ArrayBuffer(0);
    }
    else {
      // the page keeps it
      result = buffer;
    }
    await seen(Number(data.headers?.['X-Radbas-Batch'] ?? 0));
    return settle(data.status, result);
  };

  // how bytes and large JSON go, null if they can't (they're posted)
  const exchange = shared ? viaShared : ipc !== null ? viaFetch : null;
  window.__radbasIpc = exchange !== null;

  // *fields*: the rest of the message, as JSON members
  const viaPost = (id, action, fields) => new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject });
    post(`{"id":${id},"action":${JSON.stringify(action)},${fields}}`);
  });
  window.__reply = (id, result, kind) => {
    const call = pending.get(id);
    if (!call) {
      return;
    }
    pending.delete(id);
    if (kind === 1) {
      call.resolve(fromBase64(result));
    }
    else if (kind === 2) {
      exchange(++next, resultAction, String(result), false).then(call.resolve, call.reject);
    }
    else if (kind === 3) {
      call.reject(result);
    }
    else {
      call.resolve(result);
    }
  };
  window.__channel = (id, data) => channels.get(id)?.(data);

  const send = async (id, action, payload) => {
    if (isBytes(payload)) {
      if (exchange !== null) {
        return exchange(id, action, payload, true);
      }
      return viaPost(id, action, `"bytes":"${toBase64(asBytes(payload))}"`);
    }
    const json = JSON.stringify(payload) ?? 'null';
    if (exchange !== null && json.length >= largeCall) {
      return exchange(id, action, json, false);
    }
    return viaPost(id, action, `"payload":${json}${exchange !== null ? ',"raw":true' : ''}`);
  };

  window.__call = (action, payload, { onMessage, signal } = {}) => {
    if (signal?.aborted) {
      return Promise.reject(signal.reason);
    }
    const id = ++next;
    if (onMessage) {
      channels.set(id, onMessage);
    }
    let abort;
    const aborted = new Promise((_, reject) => {
      abort = () => {
        reject(signal.reason);
        post(`{"cancel":${id}}`);
      };
      signal?.addEventListener('abort', abort, { once: true });
    });
    return Promise.race([send(id, action, payload), aborted]).finally(() => {
      signal?.removeEventListener('abort', abort);
      channels.delete(id);
      pending.delete(id);
    });
  };

  // a new page, before any of its calls: the calls of the page before are
  // let go (`on_page_load`)
  post(page);

  // see `show_when_ready`: loaded, module scripts run, fonts in use loaded
  addEventListener('load', () => {
    (document.fonts?.ready ?? Promise.resolve()).then(() => post(ready));
  }, { once: true });
};
