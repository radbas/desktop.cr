import { win } from '@radbas/desktop';
import { GripVertical } from 'lucide';
import { component, h, onRemove } from '../../lib/component';
import { followStats } from '../../state/widget';
import { Icon } from '../icon.component';
import styles from './widget.module.css';

const count = (value: number, label: string) =>
  h('div', { class: styles.count }, [
    h('span', { class: styles.value }, value.toLocaleString()),
    h('span', { class: styles.unit }, label),
  ]);

/**
 * The note stats widget's page: the window has no native buttons and can't be
 * resized (`fixedSize`), the grip on the left moves it (`data-window-drag`, without
 * `data-window-minmax`), Escape closes it.
 */
export const Widget = component(() => {
  const { stats, stop } = followStats();
  onRemove(stop);

  const handleKeydown = (e: KeyboardEvent) => {
    if (e.key === 'Escape') {
      void win.close();
    }
  };
  window.addEventListener('keydown', handleKeydown);
  onRemove(() => window.removeEventListener('keydown', handleKeydown));

  return () => {
    const s = stats.value;
    return h('div', { class: styles.widget }, [
      // `installDefaults` handles the attribute; its children aren't
      // hit-testable, so a press on them still drags
      h('div', { 'class': styles.handle, 'data-window-drag': '', 'title': 'Drag to move, Esc to close' }, [
        h(Icon, { node: GripVertical, size: 20 }),
      ]),
      h('div', { class: styles.body }, [
        h('div', { class: styles.caption }, [
          h('span', { class: styles.name }, s?.name ?? 'Note stats'),
          s?.dirty && h('span', { class: styles.modified }, '●'),
        ]),
        s
          ? h('div', { class: styles.counts }, [count(s.words, 'words'), count(s.lines, 'lines'), count(s.chars, 'chars')])
          : h('div', { class: styles.empty }, 'Waiting for a note…'),
      ]),
    ]);
  };
});
