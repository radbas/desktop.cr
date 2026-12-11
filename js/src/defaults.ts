import type { Edge } from './window.ts';
import { log } from './log.ts';
import { win } from './window.ts';

// with Ctrl / Cmd: find, find next, reload, print
const MOD_KEYS = new Set(['f', 'g', 'r', 'p']);
// with Ctrl / Cmd: zoom in (`+`, `=` without Shift on US layouts), out, reset
const ZOOM_KEYS = new Set(['+', '-', '=', '0']);

/**
 * Browser shortcuts that make no sense in the app: reload, find, print and
 * history navigation (keys and the mouse back / forward buttons), which
 * would replace the app with the previous page.
 */
export const disableHotkeys = () => {
  window.addEventListener('keydown', (e: KeyboardEvent) => {
    // Ctrl on Windows / Linux, Cmd on macOS
    const mod = e.ctrlKey || e.metaKey;
    if (
      /^F\d{1,2}$/.test(e.key) // function keys, not Shift+F
      || (mod && MOD_KEYS.has(e.key.toLowerCase()))
      || (e.altKey && (e.key === 'ArrowLeft' || e.key === 'ArrowRight'))
      || e.key === 'BrowserBack' || e.key === 'BrowserForward'
    ) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  });

  // mouse back (3) / forward (4)
  const blockHistoryButtons = (e: MouseEvent) => {
    if (e.button === 3 || e.button === 4) {
      e.preventDefault();
    }
  };
  window.addEventListener('mouseup', blockHistoryButtons);
  window.addEventListener('auxclick', blockHistoryButtons);
};

/**
 * Page zoom by keys (Ctrl / Cmd with + - 0), Ctrl + wheel and pinch. The
 * window also switches its web view's own zoom off where it has one, this
 * covers what reaches the page first.
 */
export const disableZoom = () => {
  window.addEventListener('keydown', (e: KeyboardEvent) => {
    if ((e.ctrlKey || e.metaKey) && ZOOM_KEYS.has(e.key)) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  });

  // a touchpad pinch arrives as a wheel with ctrlKey (Chromium)
  window.addEventListener('wheel', (e) => {
    if (e.ctrlKey) {
      e.preventDefault();
    }
  }, { passive: false });

  // touchscreen pinch, the web view only zooms if the page doesn't handle it
  window.addEventListener('touchmove', (e) => {
    if (e.touches.length > 1) {
      e.preventDefault();
    }
  }, { passive: false });
};

export const disableContextMenu = () => {
  window.addEventListener('contextmenu', (e) => {
    e.preventDefault();
    e.stopPropagation();
  });
};

const EXTERNAL = new Set(['http:', 'https:', 'mailto:']);

/**
 * A followed link replaces the app, and the new page still gets `__call`.
 * Drops every navigation by a link, in-page `#anchors` excepted, and hands
 * web and mail links to `open` if given: `openUrl` from
 * `@radbas/desktop/shell` opens them in the system browser.
 */
export const interceptLinks = (open?: (url: string) => Promise<unknown>) => {
  const handle = (e: MouseEvent) => {
    const link = e.target instanceof Element ? e.target.closest('a[href]') : null;
    if (!(link instanceof HTMLAnchorElement) || link.getAttribute('href')?.startsWith('#') || e.defaultPrevented) {
      return;
    }
    e.preventDefault();
    const url = new URL(link.href);
    if (open && EXTERNAL.has(url.protocol)) {
      open(url.href).catch(console.error);
    }
  };
  window.addEventListener('click', handle);
  window.addEventListener('auxclick', handle);
};

/**
 * A dropped file or link navigates the web view away from the app. These run
 * last (on `window`, bubbling), so components can still accept drops by
 * calling `preventDefault()` in their own `dragover` / `drop` handlers.
 */
export const disableDrop = () => {
  window.addEventListener('dragover', (e) => {
    if (!e.defaultPrevented && e.dataTransfer) {
      e.preventDefault();
      e.dataTransfer.dropEffect = 'none';
    }
  });
  window.addEventListener('drop', e => e.preventDefault());
};

const attribute = (target: EventTarget | null, name: string) =>
  (target as Element | null)?.getAttribute?.(name) ?? null;

/**
 * Window controls in the markup, each one a `win` call. They act on presses
 * on the element itself, not its children: make children that should act
 * too `pointer-events: none`.
 *
 * - `data-window-drag`: `win.drag()` once the pointer moves while pressed
 * - `data-window-minmax`: `win.minmax()` on double click, not after a drag
 * - `data-window-resize="n"`: `win.resize(edge)` on press
 *
 * ```html
 * <header data-window-drag data-window-minmax>…</header>
 * ```
 */
export const enableWindowAttributes = () => {
  // On Linux the page gets the button release as soon as a drag starts, two
  // quick drags would be a double click.
  let dragged = false;
  // of the last press, a release outside the window can be missing
  let listeners = new AbortController();

  window.addEventListener('pointerdown', (e) => {
    dragged = false;
    listeners.abort();
    if (e.button !== 0) {
      return;
    }
    const edge = attribute(e.target, 'data-window-resize');
    if (edge !== null) {
      win.resize(edge as Edge).catch(console.error);
      return;
    }
    if (attribute(e.target, 'data-window-drag') === null) {
      return;
    }
    listeners = new AbortController();
    const { signal } = listeners;
    const stop = () => listeners.abort();
    window.addEventListener('pointermove', () => {
      stop();
      dragged = true;
      win.drag().catch(console.error);
    }, { signal });
    window.addEventListener('pointerup', stop, { signal });
    window.addEventListener('pointercancel', stop, { signal });
  });

  window.addEventListener('dblclick', (e) => {
    if (!dragged && attribute(e.target, 'data-window-minmax') !== null) {
      win.minmax().catch(console.error);
    }
  });
};

const MAX_FORWARDED = 100;

const format = (value: unknown): string => {
  if (value instanceof Error) {
    // JavaScriptCore's stack has no message
    return `${value}\n${value.stack ?? ''}`;
  }
  if (typeof value === 'string') {
    return value;
  }
  try {
    return JSON.stringify(value);
  }
  catch {
    return String(value);
  }
};

/**
 * Release builds have no dev tools: writes uncaught errors, unhandled
 * rejections and `console.error` to the app log. Stops after 100 messages so
 * an error in a loop can't fill the disk.
 */
export const forwardErrors = () => {
  let count = 0;
  const send = (message: string) => {
    if (++count <= MAX_FORWARDED) {
      log('error', message);
    }
  };

  // `e.error` is null when the browser hides the details (a script from
  // another origin)
  window.addEventListener('error', e =>
    send(e.error instanceof Error ? format(e.error) : `${e.message} (${e.filename}:${e.lineno}:${e.colno})`));
  window.addEventListener('unhandledrejection', e => send(`unhandled rejection: ${format(e.reason)}`));

  const consoleError = console.error.bind(console);
  console.error = (...args: unknown[]) => {
    consoleError(...args);
    send(args.map(format).join(' '));
  };
};

export type DefaultsOptions = {
  /** opens the web and mail links the page follows, see `interceptLinks` */
  openUrl?: (url: string) => Promise<unknown>;
};

/**
 * What every app wants: page errors in the app log, no zoom, no navigating
 * away by links or drops, no browser shortcuts or context menu, and the
 * `data-window-*` attributes (`enableWindowAttributes`). Debug
 * builds (`window.__debug`) keep the shortcuts and the context menu for the
 * dev tools. Followed links go nowhere unless `openUrl` is given:
 *
 * ```ts
 * import { openUrl } from '@radbas/desktop/shell';
 * installDefaults({ openUrl });
 * ```
 */
export const installDefaults = (options: DefaultsOptions = {}) => {
  forwardErrors();
  disableZoom();
  if (window.__debug !== true) {
    disableHotkeys();
    disableContextMenu();
  }
  disableDrop();
  interceptLinks(options.openUrl);
  enableWindowAttributes();
};
