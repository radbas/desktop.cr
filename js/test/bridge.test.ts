/// <reference types="vite/client" />
import { describe, expect, it } from 'vitest';
import source from '../inject/bridge.js?raw';

type Call = (action: string, payload?: unknown, options?: { onMessage?: (data: unknown) => void; signal?: AbortSignal }) => Promise<unknown>;

type Page = {
  posted: string[];
  call: Call;
  reply: (id: number, result: unknown, kind?: number) => void;
  channel: (id: number, data: unknown) => void;
  batch: (n: number) => void;
  ipc: boolean;
  /** fires the page's `load` event */
  loaded: () => void;
};

const CONFIG = {
  ipcPath: '__ipc/',
  largeCall: 64 * 1024,
  resultAction: '__result',
  ready: '__ready',
  page: '__page',
  sharedSend: '__send',
  sharedFilled: '__filled',
};

// Runs the script the shard injects (see `WebView.bridge`) with stand-ins
// for the globals it uses, as the shard calls it.
const load = ({ origin = null as string | null, fetch = undefined as typeof globalThis.fetch | undefined } = {}): Page => {
  const posted: string[] = [];
  const listeners = new Map<string, () => void>();
  const win: Record<string, unknown> = {};
  const location = { href: 'radbas://app/index.html' };
  const document = { fonts: { ready: Promise.resolve() } };
  const addEventListener = (type: string, listener: () => void) => listeners.set(type, listener);
  // eslint-disable-next-line no-new-func -- the script is a function expression, run like the web view does
  const define = new Function('window', 'location', 'addEventListener', 'document', 'fetch', `return (${source.trim().replace(/;$/, '')});`);
  const bridge = define(win, location, addEventListener, document, fetch) as (post: (message: string) => void, config: object) => void;
  bridge(message => posted.push(message), { ...CONFIG, origin, shared: false });
  return {
    posted,
    call: win.__call as Call,
    reply: win.__reply as Page['reply'],
    channel: win.__channel as Page['channel'],
    batch: win.__batch as Page['batch'],
    ipc: win.__radbasIpc as boolean,
    loaded: () => listeners.get('load')?.(),
  };
};

// the posted call with *action*
const posted = (page: Page, action: string) => {
  const message = page.posted.map(m => (m.startsWith('{') ? JSON.parse(m) : null)).find(m => m?.action === action);
  expect(message).toBeDefined();
  return message as { id: number; action: string; payload?: unknown; bytes?: string; raw?: boolean };
};

const response = (body: string, headers: Record<string, string>, status = 200) =>
  new Response(body, { status, headers });

describe('bridge', () => {
  it('tells Crystal a new page started, before anything else', () => {
    const page = load();
    expect(page.posted).toEqual(['__page']);
  });

  it('posts READY once the page and its fonts have loaded', async () => {
    const page = load();
    page.loaded();
    await Promise.resolve();
    await Promise.resolve();
    expect(page.posted).toContain('__ready');
  });

  it('posts a small call and settles it with the reply', async () => {
    const page = load();
    const result = page.call('greet', { name: 'you' });
    const message = posted(page, 'greet');
    expect(message.payload).toEqual({ name: 'you' });
    page.reply(message.id, 'hi you');
    await expect(result).resolves.toBe('hi you');
  });

  it('resolves a result that only looks like an error', async () => {
    const page = load();
    const result = page.call('echo', null);
    page.reply(posted(page, 'echo').id, { error: true, message: 'mine' });
    await expect(result).resolves.toEqual({ error: true, message: 'mine' });
  });

  it('rejects with the handler\'s error (kind 3)', async () => {
    const page = load();
    const result = page.call('fail', null);
    page.reply(posted(page, 'fail').id, { error: true, message: 'nope' }, 3);
    await expect(result).rejects.toEqual({ error: true, message: 'nope' });
  });

  it('sends bytes as base64 without a way for them, and gets them back as an ArrayBuffer (kind 1)', async () => {
    const page = load();
    expect(page.ipc).toBe(false);
    const result = page.call('echo', new Uint8Array([1, 2, 250]));
    const message = posted(page, 'echo');
    expect(message.bytes).toBe(btoa(String.fromCharCode(1, 2, 250)));
    page.reply(message.id, message.bytes, 1);
    expect(new Uint8Array(await result as ArrayBuffer)).toEqual(new Uint8Array([1, 2, 250]));
  });

  it('ignores a reply to a call it doesn\'t know (a page from before a reload)', () => {
    const page = load();
    expect(() => page.reply(1, 'late')).not.toThrow();
  });

  it('hands a call\'s messages to its onMessage', async () => {
    const page = load();
    const seen: unknown[] = [];
    const result = page.call('count', 2, { onMessage: data => seen.push(data) });
    const { id } = posted(page, 'count');
    page.channel(id, 0);
    page.channel(id, 1);
    page.reply(id, 'done');
    await result;
    page.channel(id, 2);
    expect(seen).toEqual([0, 1]);
  });

  it('rejects an aborted call at once and tells Crystal', async () => {
    const page = load();
    const controller = new AbortController();
    const result = page.call('slow', null, { signal: controller.signal });
    controller.abort();
    await expect(result).rejects.toHaveProperty('name', 'AbortError');
    expect(page.posted).toContain(`{"cancel":${posted(page, 'slow').id}}`);
  });

  describe('with fetch (the embedded page)', () => {
    it('fetches bytes and large JSON, posts small JSON with raw', async () => {
      const requests: { url: string; body: unknown }[] = [];
      const fetch = async (url: string | URL | Request, init?: RequestInit) => {
        requests.push({ url: String(url), body: init?.body });
        return response('42', { 'Content-Type': 'application/json' });
      };
      const page = load({ origin: 'radbas://app/', fetch: fetch as typeof globalThis.fetch });
      expect(page.ipc).toBe(true);
      await expect(page.call('size', 'x'.repeat(CONFIG.largeCall))).resolves.toBe(42);
      await expect(page.call('size', new Uint8Array(3))).resolves.toBe(42);
      expect(requests.map(r => r.url)).toEqual([
        expect.stringMatching(/^radbas:\/\/app\/__ipc\/\d+\/size$/),
        expect.stringMatching(/^radbas:\/\/app\/__ipc\/\d+\/size$/),
      ]);
      page.call('small', 1);
      expect(posted(page, 'small').raw).toBe(true);
    });

    it('rejects with the handler\'s error on a 500, with the text otherwise', async () => {
      let next = response(JSON.stringify({ error: true, message: 'nope' }), { 'Content-Type': 'application/json' }, 500);
      const fetch = async () => next;
      const page = load({ origin: 'radbas://app/', fetch: fetch as typeof globalThis.fetch });
      await expect(page.call('fail', new Uint8Array(1))).rejects.toEqual({ error: true, message: 'nope' });
      next = response('not allowed', { 'Content-Type': 'text/plain' }, 403);
      await expect(page.call('fail', new Uint8Array(1))).rejects.toThrow('not allowed');
    });

    it('settles a call only once the batch its reply names has arrived', async () => {
      const fetch = async () => response('"done"', { 'Content-Type': 'application/json', 'X-Radbas-Batch': '2' });
      const page = load({ origin: 'radbas://app/', fetch: fetch as typeof globalThis.fetch });
      let settled = false;
      const result = page.call('work', new Uint8Array(1)).then((value) => {
        settled = true;
        return value;
      });
      await new Promise(resolve => setTimeout(resolve, 10));
      expect(settled).toBe(false);
      page.batch(1);
      await new Promise(resolve => setTimeout(resolve, 10));
      expect(settled).toBe(false);
      page.batch(2);
      await expect(result).resolves.toBe('done');
    });

    it('gets a large result of a posted call with the result action (kind 2)', async () => {
      const urls: string[] = [];
      const fetch = async (url: string | URL | Request) => {
        urls.push(String(url));
        return response('[1,2]', { 'Content-Type': 'application/json' });
      };
      const page = load({ origin: 'radbas://app/', fetch: fetch as typeof globalThis.fetch });
      const result = page.call('rows', 1);
      page.reply(posted(page, 'rows').id, 7, 2);
      await expect(result).resolves.toEqual([1, 2]);
      expect(urls[0]).toMatch(/\/__ipc\/\d+\/__result$/);
    });
  });
});
