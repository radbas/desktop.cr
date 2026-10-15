import type { WindowState } from './api';

// Stand-in for the Crystal side when the page runs in a normal browser
// (`pnpm dev`). Only imported in dev builds, see main.ts.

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
      return { error: true, message: `'${action}' is not available in the dev bridge` };
    }
    return handler(payload) ?? null;
  };
}
