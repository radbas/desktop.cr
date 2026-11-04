import type { Edge } from '../../lib/api';
import { win, windowState$ } from '../../lib/api';
import { component, h } from '../../lib/component';
import { fromObservable } from '../../lib/interop';
import { Button } from '../button.component';
import styles from './titlebar.module.css';

export const Titlebar = component(() => {
  const state = fromObservable(windowState$);
  let windowDragged = false;

  // Mouse, not pointer events: on Linux WebKit never sees the button release
  // after a native drag and keeps the button pressed until the next click.
  // Meanwhile a press fires `pointermove` instead of `pointerdown`, while
  // `mousedown` still fires. Same applies to `win.resize()`.
  const handleMousedown = async (e: MouseEvent) => {
    windowDragged = false;
    if (e.target !== e.currentTarget || e.button !== 0) {
      return;
    }
    const listeners = new AbortController();
    const { signal } = listeners;
    window.addEventListener('mousemove', async () => {
      listeners.abort();
      await win.drag();
      windowDragged = true;
    }, { signal });
    window.addEventListener('mouseup', () => listeners.abort(), { signal });
  };

  const handleDblClick = async (e: MouseEvent) => {
    if (e.target !== e.currentTarget || windowDragged) {
      return;
    }
    await win.minmax();
  };

  const resizeHandle = (edge: Edge, cls: string | undefined) =>
    h('div', {
      class: cls,
      onmousedown: async (e: MouseEvent) => {
        if (e.button === 0) {
          await win.resize(edge);
        }
      },
    });

  return () => {
    const s = state.value;
    // macOS keeps its traffic lights, framed windows their native title bar
    const ownControls = s?.frameless === true && s.platform !== 'macos';
    // the web view covers the native top border on Windows, see native_window/win32.cr
    const topResize = s?.frameless === true && s.platform === 'windows' && !s.maximized;

    return h('div', {
      class: s?.platform === 'macos' ? `${styles.titlebar} ${styles.macos}` : styles.titlebar,
      onmousedown: handleMousedown,
      ondblclick: handleDblClick,
    }, ownControls && [
      h(Button, {
        onClick: async () => win.minimize(),
      }, 'Minimize'),
      h(Button, {
        onClick: async () => win.minmax(),
      }, s?.maximized ? 'Restore' : 'Maximize'),
      h(Button, {
        onClick: async () => win.close(),
      }, 'Close'),
    ], topResize && [
      resizeHandle('n', styles.resizeN),
      resizeHandle('nw', styles.resizeNw),
      resizeHandle('ne', styles.resizeNe),
    ]);
  };
});
