import type { WindowState } from './window.ts';
import './globals.ts';

// Stand-in for the Crystal side when the page runs in a normal browser
// (`pnpm dev`). Import it before anything else, and only in dev builds:
//
//   if (import.meta.env.DEV) await import('@radbas/desktop/dev-bridge');

const state: WindowState = { frameless: true, maximized: false, platform: 'linux' };

const setMaximized = (maximized: boolean) => {
  state.maximized = maximized;
  // a real maximize resizes the page, lib/api listens for that
  window.dispatchEvent(new Event('resize'));
};

const handlers: Record<string, (payload: unknown) => unknown> = {
  'window': (payload) => {
    switch (payload) {
      case 'maximize': return setMaximized(true);
      case 'restore': return setMaximized(false);
      case 'minmax': return setMaximized(!state.maximized);
      case 'state': return { ...state };
      default: return null; // drag, resize:<edge>, minimize, close
    }
  },
  // the browser console has it already
  'log': () => null,
  // there's no close request without the app
  'window/close_seen': () => null,
  // one window, this page
  'window/list': () => [{ label: 'main', title: document.title, focused: true, owner: null }],
  'window/focus': () => null,
  'window/close': () => null,
  'window/open': () => {
    // rejects like a handler's error, which is a plain object on the wire
    // eslint-disable-next-line no-throw-literal
    throw { error: true, message: 'more windows need the app' };
  },
  'window/publish': (payload) => {
    const { to, topic, data } = payload as { to?: string; topic: string; data: unknown };
    if (to && to !== 'main') {
      // eslint-disable-next-line no-throw-literal
      throw { error: true, message: `no window '${to}'` };
    }
    window.__message?.(topic, data);
    return null;
  },
  'app/quit': () => null,
  // browsers don't give out paths, behave as if cancelled
  'dialog/open': () => {
    console.warn('[dev-bridge] native file dialogs need the app, returning null');
    return null;
  },
  'dialog/save': () => {
    console.warn('[dev-bridge] native file dialogs need the app, returning null');
    return null;
  },
  'shell/open_url': (payload) => {
    window.open(String(payload), '_blank', 'noopener');
    return null;
  },
};

if (typeof window.__call === 'undefined') {
  window.__call = async (action, payload) => {
    const handler = handlers[action];
    if (!handler) {
      console.warn(`[dev-bridge] no handler for '${action}'`);
      // rejects like a handler's error, which is a plain object on the wire
      // eslint-disable-next-line no-throw-literal
      throw { error: true, message: `'${action}' is not available in the dev bridge` };
    }
    return handler(payload) ?? null;
  };
}
