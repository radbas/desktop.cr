import { component, h, onRemove } from '../lib/component';
import { clampWidth, left, right } from '../state/layout';
import { newWindow, openFile, save, saveAs } from '../state/notes';
import { shareStats, toggleWidget } from '../state/widget';
import styles from './app.module.css';
import { Editor } from './editor/editor.component';
import { FolderPanel } from './panels/folder-panel.component';
import { OutlinePanel } from './panels/outline-panel.component';
import { Splitter } from './splitter.component';
import { Statusbar } from './statusbar/statusbar.component';
import { Titlebar } from './titlebar/titlebar.component';

// Ctrl on Windows / Linux, Cmd on macOS; `code`, as Alt changes `key` on macOS
const shortcut = (e: KeyboardEvent): (() => unknown) | null => {
  if (!(e.ctrlKey || e.metaKey) || e.repeat) {
    return null;
  }
  switch (e.code) {
    case 'KeyO': return openFile;
    case 'KeyN': return e.shiftKey ? newWindow : null;
    case 'KeyM': return e.shiftKey ? toggleWidget : null;
    case 'KeyS': return e.shiftKey ? saveAs : save;
    case 'KeyB': return e.altKey ? right.toggle : left.toggle;
    default: return null;
  }
};

/**
 * Title bar, status bar and between them the folder sidebar, the editor and
 * the outline sidebar. The editor column takes what is left and has a minimum,
 * below it the grid shrinks the sidebars (`minmax(0, width)`).
 */
export const App = component(() => {
  const handleKeydown = (e: KeyboardEvent) => {
    const action = shortcut(e);
    if (action) {
      e.preventDefault();
      void action();
    }
  };
  window.addEventListener('keydown', handleKeydown);
  onRemove(() => window.removeEventListener('keydown', handleKeydown));
  // the note's counts for the widget, see state/widget.ts
  onRemove(shareStats());

  return () => {
    const leftOpen = left.open.value;
    const rightOpen = right.open.value;
    const columns = [
      leftOpen && `minmax(0, ${left.width.value}px) auto`,
      'minmax(280px, 1fr)',
      rightOpen && `auto minmax(0, ${right.width.value}px)`,
    ].filter(Boolean).join(' ');

    return h('div', { class: styles.app }, [
      h(Titlebar),
      h('main', { class: styles.body, style: { 'grid-template-columns': columns } }, [
        leftOpen && [
          h(FolderPanel),
          h(Splitter, { side: 'left', onResize: w => (left.width.value = clampWidth(w)), onReset: left.reset }),
        ],
        h(Editor),
        rightOpen && [
          h(Splitter, { side: 'right', onResize: w => (right.width.value = clampWidth(w)), onReset: right.reset }),
          h(OutlinePanel),
        ],
      ]),
      h(Statusbar),
    ]);
  };
});
