import { openUrl } from './api';

export const disableHotkeys = () => {
  window.addEventListener('keydown', (e: KeyboardEvent) => {
    // Ctrl on Windows / Linux, Cmd on macOS
    const mod = e.ctrlKey || e.metaKey;
    const key = e.key.toLowerCase();
    if (
      /^F\d{1,2}$/.test(e.key) // function keys, not Shift+F
      || (mod && (key === 'f' || key === 'r'))
    ) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  });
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
 * Opens web and mail links in the system browser instead and drops all
 * other navigations, in-page `#anchors` excepted.
 */
export const interceptLinks = () => {
  const handle = (e: MouseEvent) => {
    const link = e.target instanceof Element ? e.target.closest('a[href]') : null;
    if (!(link instanceof HTMLAnchorElement) || e.defaultPrevented) {
      return;
    }
    const url = new URL(link.href);
    if (url.href.split('#')[0] === location.href.split('#')[0] && url.hash) {
      return;
    }
    e.preventDefault();
    if (EXTERNAL.has(url.protocol)) {
      openUrl(url.href).catch(console.error);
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
