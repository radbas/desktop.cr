import { Hash } from 'lucide';
import { component, h } from '../../lib/component';
import { headings, stats } from '../../state/notes';
import { jumpToLine } from '../editor/editor.component';
import { Icon } from '../icon.component';
import styles from './panels.module.css';

const SIZE_UNITS = ['B', 'KB', 'MB'];

const formatSize = (bytes: number) => {
  let size = bytes;
  let unit = 0;
  while (size >= 1024 && unit < SIZE_UNITS.length - 1) {
    size /= 1024;
    unit++;
  }
  return `${unit === 0 ? size : size.toFixed(1)} ${SIZE_UNITS[unit]}`;
};

/** right sidebar: the headings of the note and some counts */
export const OutlinePanel = component(() => {
  return () => {
    const s = stats.value;

    return h('aside', { class: styles.panel }, [
      h('section', { class: `${styles.section} ${styles.grow}` }, [
        h('div', { class: styles.header }, h('span', 'Outline')),
        headings.value.length === 0
          ? h('div', { class: styles.empty }, 'No # headings.')
          : h('div', { class: styles.list }, headings.value.map(heading =>
              h('button', {
                type: 'button',
                class: styles.item,
                style: { 'padding-left': `${8 + (heading.level - 1) * 12}px` },
                title: `Line ${heading.line}`,
                onclick: () => jumpToLine(heading.line),
              }, [
                h(Icon, { node: Hash, size: 12 }),
                h('span', heading.title),
              ]),
            )),
      ]),
      h('section', { class: styles.section }, [
        h('div', { class: styles.header }, h('span', 'Info')),
        h('dl', { class: styles.facts }, [
          h('dt', 'Lines'),
          h('dd', s.lines.toLocaleString()),
          h('dt', 'Words'),
          h('dd', s.words.toLocaleString()),
          h('dt', 'Characters'),
          h('dd', s.chars.toLocaleString()),
          h('dt', 'Size'),
          h('dd', formatSize(s.bytes)),
        ]),
      ]),
    ]);
  };
});
