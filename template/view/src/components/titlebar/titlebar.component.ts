import type { Edge } from '@radbas/desktop';
import { onWindowState, win } from '@radbas/desktop';
import { Copy, Minus, NotebookPen, Square, X } from 'lucide';
import { component, h } from '../../lib/component';
import { fromSubscription } from '../../lib/interop';
import { closeWindow, dirty, name } from '../../state/notes';
import { Button } from '../button.component';
import { Icon } from '../icon.component';
import styles from './titlebar.module.css';

// NAME from radbas-desktop.env, also the <title> in index.html
const APP_NAME = document.title;

export const Titlebar = component(() => {
  const state = fromSubscription(onWindowState);

  // `installDefaults` handles the data-window-* attributes
  const resizeHandle = (edge: Edge, cls: string | undefined) =>
    h('div', { 'class': cls, 'data-window-resize': edge });

  return () => {
    const s = state.value;
    // macOS keeps its traffic lights, framed windows their native title bar
    const ownControls = s?.frameless === true && s.platform !== 'macos';
    // the web view covers the native top border on Windows, see native_window/win32.cr
    const topResize = s?.frameless === true && s.platform === 'windows' && !s.maximized;
    const title = `${name.value}${dirty.value ? ' •' : ''} — ${APP_NAME}`;
    document.title = title;

    return h('div', {
      'class': s?.platform === 'macos' ? `${styles.titlebar} ${styles.macos}` : styles.titlebar,
      'data-window-drag': '',
      'data-window-minmax': '',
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
          onClick: closeWindow,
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
