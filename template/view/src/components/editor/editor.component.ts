import { AppWindow, FilePlus, FileText, FolderOpen, PictureInPicture2, Save, SaveAll, TextWrap } from 'lucide';
import { component, h, onCreate, onRemove } from '../../lib/component';
import { wrap } from '../../state/layout';
import { cursor, dirty, name, newNote, newWindow, openFile, openFolder, pending, resolvePending, save, saveAs, text } from '../../state/notes';
import { toggleWidget, widgetOpen } from '../../state/widget';
import { Button } from '../button.component';
import { Icon } from '../icon.component';
import styles from './editor.module.css';

// the one editor, for `jumpToLine` from the outline
let textarea: HTMLTextAreaElement | null = null;

const updateCursor = (el: HTMLTextAreaElement) => {
  const before = el.value.slice(0, el.selectionStart);
  const line = before.split('\n').length;
  const col = before.length - before.lastIndexOf('\n');
  if (line !== cursor.value.line || col !== cursor.value.col) {
    cursor.value = { line, col };
  }
};

/** puts the caret at the start of `line` (1-based) and scrolls it into view */
export const jumpToLine = (line: number) => {
  const el = textarea;
  if (!el) {
    return;
  }
  const lines = el.value.split('\n').slice(0, line - 1);
  const pos = lines.reduce((sum, l) => sum + l.length + 1, 0);
  el.focus();
  el.setSelectionRange(pos, pos);
  // exact without wrapping, close enough with it
  const lineHeight = Number.parseFloat(getComputedStyle(el).lineHeight) || 20;
  el.scrollTop = Math.max(0, (line - 1) * lineHeight - el.clientHeight / 3);
  updateCursor(el);
};

const handleKeydown = (e: KeyboardEvent) => {
  const el = e.currentTarget;
  if (e.key !== 'Tab' || e.ctrlKey || e.metaKey || e.altKey || e.shiftKey || !(el instanceof HTMLTextAreaElement)) {
    return;
  }
  // a tab instead of moving the focus; insertText keeps the undo history
  e.preventDefault();
  if (!document.execCommand('insertText', false, '\t')) {
    el.setRangeText('\t', el.selectionStart, el.selectionEnd, 'end');
    text.value = el.value;
  }
};

const tool = (icon: Parameters<typeof Icon>[0]['attrs']['node'], label: string, title: string, onClick: () => unknown, extra: { pressed?: boolean; disabled?: boolean } = {}) =>
  h(Button, { title, onClick: () => void onClick(), ...extra }, [
    h(Icon, { node: icon, size: 15 }),
    h('span', { class: styles.label }, label),
  ]);

export const Editor = component(() => {
  onCreate((vnode) => {
    textarea = vnode.dom.querySelector('textarea');
  });
  onRemove(() => {
    textarea = null;
  });

  const syncCursor = (e: Event) => {
    if (e.currentTarget instanceof HTMLTextAreaElement) {
      updateCursor(e.currentTarget);
    }
  };

  return () =>
    h('div', { class: styles.editor }, [
      h('div', { class: styles.toolbar }, h('div', { class: styles.tools }, [
        tool(FilePlus, 'New', 'New note', newNote),
        tool(FileText, 'Open', 'Open a note (Ctrl+O)', openFile),
        tool(FolderOpen, 'Folder', 'Open a folder of notes', openFolder),
        tool(Save, 'Save', 'Save (Ctrl+S)', save, { disabled: !dirty.value }),
        tool(SaveAll, 'Save as', 'Save as (Ctrl+Shift+S)', saveAs),
        h('div', { class: styles.spacer }),
        tool(AppWindow, 'Window', 'New window (Ctrl+Shift+N)', newWindow),
        tool(PictureInPicture2, 'Widget', 'Note stats widget (Ctrl+Shift+M)', toggleWidget, { pressed: widgetOpen.value }),
        tool(TextWrap, 'Wrap', 'Wrap long lines', () => (wrap.value = !wrap.value), { pressed: wrap.value }),
      ])),
      pending.value && h('div', { class: styles.banner }, [
        h('span', `${name.value} has unsaved changes.`),
        h('div', { class: styles.bannerActions }, [
          h(Button, { onClick: () => void resolvePending('save') }, 'Save'),
          h(Button, { onClick: () => void resolvePending('discard') }, 'Don\'t save'),
          h(Button, { ghost: true, onClick: () => void resolvePending('cancel') }, 'Cancel'),
        ]),
      ]),
      h('textarea', {
        class: wrap.value ? styles.text : `${styles.text} ${styles.nowrap}`,
        wrap: wrap.value ? 'soft' : 'off',
        spellcheck: false,
        value: text.value,
        oninput: (e: Event) => {
          const el = e.currentTarget as HTMLTextAreaElement;
          text.value = el.value;
          updateCursor(el);
        },
        onkeydown: handleKeydown,
        onkeyup: syncCursor,
        onclick: syncCursor,
        onselect: syncCursor,
        onfocus: syncCursor,
      }),
    ]);
});
