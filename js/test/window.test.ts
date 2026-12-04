import { beforeAll, beforeEach, describe, expect, it } from 'vitest';

type Sent = { action: string; payload: unknown };

const sent: Sent[] = [];
let answer: (action: string, payload: unknown) => unknown = () => null;

// what the shard installs before any page script, see `App#load_page`
const page = globalThis as unknown as Window & typeof globalThis;
page.__radbasWindow = 'settings';
page.__call = async (action, payload) => {
  sent.push({ action, payload });
  return answer(action, payload);
};

let api: typeof import('../src/index.ts');

beforeAll(async () => {
  // the modules use `window`, like in the page
  (globalThis as { window?: unknown }).window = globalThis;
  api = await import('../src/index.ts');
});

beforeEach(() => {
  sent.length = 0;
  answer = () => null;
});

describe('win', () => {
  it('knows its label', () => {
    expect(api.win.label).toBe('settings');
  });

  it('closes itself', async () => {
    await api.win.close();
    expect(sent).toEqual([{ action: 'window', payload: 'close' }]);
  });
});

describe('windows', () => {
  it('opens a window with its options', async () => {
    answer = () => ({ label: 'about' });
    const label = await api.windows.open('about', { path: 'index.html#/about', size: [400, 300], owner: true });
    expect(label).toBe('about');
    expect(sent).toEqual([{
      action: 'window/open',
      payload: { label: 'about', path: 'index.html#/about', size: [400, 300], owner: true },
    }]);
  });

  it('closes and focuses this window or another one', async () => {
    await api.windows.close();
    await api.windows.close('main');
    await api.windows.focus('main');
    expect(sent).toEqual([
      { action: 'window/close', payload: null },
      { action: 'window/close', payload: 'main' },
      { action: 'window/focus', payload: 'main' },
    ]);
  });

  it('rejects with the handler\'s error', async () => {
    // a handler's error is a plain object on the wire
    // eslint-disable-next-line prefer-promise-reject-errors
    answer = () => Promise.reject({ error: true, message: 'invalid window label \'a b\'' });
    await expect(api.windows.open('a b')).rejects.toThrow(new api.ApiError('invalid window label \'a b\''));
  });
});

describe('publish', () => {
  it('sends to every window or one', async () => {
    await api.publish('saved', { id: 1 });
    await api.publishTo('main', 'saved');
    expect(sent).toEqual([
      { action: 'window/publish', payload: { topic: 'saved', data: { id: 1 } } },
      { action: 'window/publish', payload: { to: 'main', topic: 'saved', data: null } },
    ]);
  });

  it('arrives at onTopic', () => {
    const got: unknown[] = [];
    const stop = api.onTopic('saved', data => got.push(data));
    page.__message?.('saved', { id: 1 });
    stop();
    page.__message?.('saved', { id: 2 });
    expect(got).toEqual([{ id: 1 }]);
  });
});

describe('onWindowEvent', () => {
  it('gets the windows that opened, closed and were focused', () => {
    const events: unknown[] = [];
    const stop = api.onWindowEvent(event => events.push(event));
    page.__message?.('window/opened', { label: 'about' });
    page.__message?.('window/focused', { label: 'about' });
    // the close request is the page's own business, see onCloseRequest
    page.__message?.('window/close', null);
    page.__message?.('window/closed', { label: 'about' });
    page.__message?.('other', { label: 'x' });
    stop();
    expect(events).toEqual([
      { kind: 'opened', label: 'about' },
      { kind: 'focused', label: 'about' },
      { kind: 'closed', label: 'about' },
    ]);
  });
});

describe('quit', () => {
  it('asks the app to quit', async () => {
    await api.quit();
    expect(sent).toEqual([{ action: 'app/quit', payload: undefined }]);
  });
});
