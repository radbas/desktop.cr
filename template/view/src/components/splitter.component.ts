import { signal } from '@preact/signals-core';
import { component, h } from '../lib/component';
import styles from './splitter.module.css';

/**
 * Drag handle between a sidebar and the editor. `side` is where the sidebar
 * is: dragging away from it makes it wider. Reports the width the sidebar
 * would get, the caller clamps it. Double click resets.
 */
export const Splitter = component<{
  side: 'left' | 'right';
  onResize: (width: number) => void;
  onReset: () => void;
}>(() => {
  const dragging = signal(false);

  return ({ attrs }) => {
    const handleMousedown = (e: MouseEvent) => {
      if (e.button !== 0 || !(e.currentTarget instanceof HTMLElement)) {
        return;
      }
      // no text selection or focus change while dragging
      e.preventDefault();
      const sidebar = attrs.side === 'left'
        ? e.currentTarget.previousElementSibling
        : e.currentTarget.nextElementSibling;
      // start from the rendered width, the grid may have shrunk the sidebar
      const startWidth = sidebar?.getBoundingClientRect().width ?? 0;
      const startX = e.clientX;
      const direction = attrs.side === 'left' ? 1 : -1;

      dragging.value = true;
      document.documentElement.classList.add('col-resizing');
      const listeners = new AbortController();
      const { signal } = listeners;
      window.addEventListener('mousemove', (move: MouseEvent) => {
        attrs.onResize(startWidth + (move.clientX - startX) * direction);
      }, { signal });
      window.addEventListener('mouseup', () => {
        dragging.value = false;
        document.documentElement.classList.remove('col-resizing');
        listeners.abort();
      }, { signal });
    };

    return h('div', {
      class: dragging.value ? `${styles.splitter} ${styles.active}` : styles.splitter,
      onmousedown: handleMousedown,
      ondblclick: attrs.onReset,
    });
  };
});
