import { win, windowState$ } from '../../lib/api';
import { component, h } from '../../lib/component';
import { fromObservable } from '../../lib/interop';
import { Button } from '../button.component';
import styles from './titlebar.module.css';

export const Titlebar = component(() => {
  const state = fromObservable(windowState$);

  const handlePointerdown = async (e: PointerEvent) => {
    if (e.target !== e.currentTarget) {
      return;
    }
    const move = async () => {
      window.removeEventListener('pointermove', move);
      await win.drag();
    };
    window.addEventListener('pointermove', move);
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
      onpointerdown: handlePointerdown,
      ondblclick: handleDblClick,
    }, h(Button, {
      onClick: async () => win.minimize(),
    }, 'Minimize'), h(Button, {
      onClick: async () => win.minmax(),
    }, state.value?.maximized ? 'Restore' : 'Maximize'), h(Button, {
      onClick: async () => win.close(),
    }, 'Close'));
});
