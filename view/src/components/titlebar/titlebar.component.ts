import { win, windowState$ } from '../../lib/api';
import { component, h } from '../../lib/component';
import { fromObservable } from '../../lib/interop';
import { Button } from '../button.component';
import styles from './titlebar.module.css';

export const Titlebar = component(() => {
  const state = fromObservable(windowState$);

  // Mouse, not pointer events: on Linux WebKit never sees the button release
  // after a native drag and keeps the button pressed until the next click.
  // Meanwhile a press fires `pointermove` instead of `pointerdown`, while
  // `mousedown` still fires. Same applies to `win.resize()`.
  const handleMousedown = async (e: MouseEvent) => {
    if (e.target !== e.currentTarget || e.button !== 0) {
      return;
    }
    const listeners = new AbortController();
    const { signal } = listeners;
    window.addEventListener('mousemove', async () => {
      listeners.abort();
      await win.drag();
    }, { signal });
    window.addEventListener('mouseup', () => listeners.abort(), { signal });
  };

  const handleDblClick = async (e: MouseEvent) => {
    if (e.target !== e.currentTarget) {
      return;
    }
    await win.minmax();
  };

  return () =>
    h('div', {
      class: styles.titlebar,
      onmousedown: handleMousedown,
      ondblclick: handleDblClick,
    }, h(Button, {
      onClick: async () => win.minimize(),
    }, 'Minimize'), h(Button, {
      onClick: async () => win.minmax(),
    }, state.value?.maximized ? 'Restore' : 'Maximize'), h(Button, {
      onClick: async () => win.close(),
    }, 'Close'));
});
