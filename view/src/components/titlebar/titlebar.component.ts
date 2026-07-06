import { component, h } from '../../lib/component';
import { Button } from '../button.component';
import styles from './titlebar.module.css';

export const Titlebar = component(() => {
  const handlePointerdown = async (e: PointerEvent) => {
    if (e.target !== e.currentTarget) {
      return;
    }
    const move = async () => {
      window.removeEventListener('pointermove', move);
      await __call('window', 'drag');
    }
    window.addEventListener('pointermove', move);
  };

  const closeHandler = async (e: MouseEvent) => {
    await __call('window', 'maximize')
  };

  const handleDblClick = async (e: MouseEvent) => {
    if (e.target !== e.currentTarget) {
      return;
    }
    await __call('window', 'minmax')
  };
  return () =>
    h('div', {
      class: styles.titlebar,
      onpointerdown: handlePointerdown,
      ondblclick: handleDblClick,
    }, h(Button, {
      onClick: closeHandler,
    }, 'Close')
    );
});
