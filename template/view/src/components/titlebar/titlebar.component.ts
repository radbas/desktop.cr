import type { Edge } from '@radbas/view';
import { onWindowState, win } from '@radbas/view';
import { Copy, Minus, NotebookPen, Square, X } from 'lucide';
import { component, h } from '../../lib/component';
import { fromSubscription } from '../../lib/interop';
import { dirty, guard, name } from '../../state/notes';
import { Button } from '../button.component';
import { Icon } from '../icon.component';
import styles from './titlebar.module.css';

// NAME from radbas-view.env, also the <title> in index.html
const APP_NAME = document.title;

export const Titlebar = component(() => {
  const state = fromSubscription(onWindowState);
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
    const title = `${name.value}${dirty.value ? ' •' : ''} — ${APP_NAME}`;
    document.title = title;

    return h('div', {
      class: s?.platform === 'macos' ? `${styles.titlebar} ${styles.macos}` : styles.titlebar,
      onmousedown: handleMousedown,
      ondblclick: handleDblClick,
    }, [
      // not hit-testable, so a press on them still drags the window
      h('div', { class: styles.title }, [
        h(Icon, { node: NotebookPen, size: 14 }),
        h('span', title),
      ]),
      ownControls && h('div', { class: styles.controls }, [
        h(Button, {
          ghost: true,
          class: styles.control,
          title: 'Minimize',
          onClick: async () => win.minimize(),
        }, h(Icon, { node: Minus, size: 14 })),
        h(Button, {
          ghost: true,
          class: styles.control,
          title: s?.maximized ? 'Restore' : 'Maximize',
          onClick: async () => win.minmax(),
        }, h(Icon, { node: s?.maximized ? Copy : Square, size: 12 })),
        h(Button, {
          ghost: true,
          class: `${styles.control} ${styles.close}`,
          title: 'Close',
          // asks about unsaved changes first
          onClick: async () => guard(async () => void await win.close()),
        }, h(Icon, { node: X, size: 14 })),
      ]),
      topResize && [
        resizeHandle('n', styles.resizeN),
        resizeHandle('nw', styles.resizeNw),
        resizeHandle('ne', styles.resizeNe),
      ],
    ]);
  };
});
