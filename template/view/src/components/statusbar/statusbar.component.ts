import { PanelLeft, PanelRight } from 'lucide';
import { component, h } from '../../lib/component';
import { left, right, viewport } from '../../state/layout';
import { cursor, dirty, path, status } from '../../state/notes';
import { Button } from '../button.component';
import { Icon } from '../icon.component';
import styles from './statusbar.module.css';

export const Statusbar = component(() => {
  return () => {
    const st = status.value;
    const { width, height } = viewport.value;

    return h('footer', { class: styles.statusbar }, h('div', { class: styles.items }, [
      h('span', { class: styles.path, title: path.value ?? undefined }, path.value ?? 'Not saved yet'),
      st && h('span', { class: st.kind === 'error' ? styles.error : styles.info, title: st.message }, st.message),
      dirty.value && h('span', { class: styles.modified }, '● Modified'),
      h('span', { class: styles.optional }, `Ln ${cursor.value.line}, Col ${cursor.value.col}`),
      h('span', { class: styles.optional, title: 'Page size in CSS pixels' }, `${width} × ${height}`),
      h('div', { class: styles.toggles }, [
        h(Button, {
          ghost: true,
          class: styles.toggle,
          pressed: left.open.value,
          title: 'Folder sidebar (Ctrl+B)',
          onClick: left.toggle,
        }, h(Icon, { node: PanelLeft, size: 14 })),
        h(Button, {
          ghost: true,
          class: styles.toggle,
          pressed: right.open.value,
          title: 'Outline sidebar (Ctrl+Alt+B)',
          onClick: right.toggle,
        }, h(Icon, { node: PanelRight, size: 14 })),
      ]),
    ]));
  };
});
