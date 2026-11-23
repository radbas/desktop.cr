import { FileText, FolderOpen, RefreshCw } from 'lucide';
import { component, h } from '../../lib/component';
import { basename } from '../../lib/fs';
import { entries, folder, openFolder, openPath, path, refreshFolder } from '../../state/notes';
import { Button } from '../button.component';
import { Icon } from '../icon.component';
import styles from './panels.module.css';

/** left sidebar: the notes in the opened folder */
export const FolderPanel = component(() => {
  return () => {
    const dir = folder.value;

    return h('aside', { class: styles.panel }, [
      h('div', { class: styles.header }, [
        h('span', dir === null ? 'Folder' : basename(dir)),
        h(Button, { ghost: true, class: styles.iconButton, title: 'Open a folder', onClick: () => void openFolder() }, h(Icon, { node: FolderOpen, size: 14 })),
        dir !== null && h(Button, { ghost: true, class: styles.iconButton, title: 'Refresh', onClick: () => void refreshFolder() }, h(Icon, { node: RefreshCw, size: 14 })),
      ]),
      dir !== null && h('div', { class: styles.subtitle, title: dir }, dir),
      dir === null
        ? h('div', { class: styles.empty }, [
            h('span', 'No folder open.'),
            h(Button, { onClick: () => void openFolder() }, 'Open folder…'),
          ])
        : entries.value.length === 0
          ? h('div', { class: styles.empty }, 'No .md or .txt files in this folder.')
          : h('div', { class: styles.list }, entries.value.map(entry =>
              h('button', {
                key: entry.path,
                type: 'button',
                class: entry.path === path.value ? `${styles.item} ${styles.active}` : styles.item,
                title: entry.path,
                onclick: () => void openPath(entry.path),
              }, [
                h(Icon, { node: FileText, size: 14 }),
                h('span', entry.name),
              ]),
            )),
    ]);
  };
});
