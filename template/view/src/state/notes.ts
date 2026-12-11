import type { DirEntry } from '../lib/fs';
import { batch, computed, signal } from '@preact/signals-core';
import { win, windows } from '@radbas/desktop';
import { dialog } from '@radbas/desktop/dialog';
import { basename, joinPath, listDir, readFile, writeFile } from '../lib/fs';

// The open note and folder, shared by the title bar, the panels and the status
// bar. Plain module state: each window has its own page, with one note.

const WELCOME = `# Welcome to Notes

A small sample app: open a folder of notes in the left sidebar, edit one here, and see its outline and counts on the right.

## Files

- Open, Save and Save as use the native file dialogs
- the Crystal side reads, writes and lists files (src/main.cr)

## Resizing

- drag the splitters next to the sidebars, double click resets them
- below 900px the outline hides, below 700px the folder too
- the toolbar drops its labels when it gets narrow
- the status bar shows the page size

## Windows

- New window (Ctrl+Shift+N) opens another one, each with its own note
- Widget (Ctrl+Shift+M) opens a small window with this note's counts: it stays on top of every window, has no buttons and moves by its handle, Esc closes it
- closing a window with unsaved changes asks first, quitting asks in each

## Shortcuts

- Ctrl+O open, Ctrl+S save, Ctrl+Shift+S save as, Ctrl+Shift+N new window, Ctrl+Shift+M widget
- Ctrl+B folder sidebar, Ctrl+Alt+B outline sidebar
- Cmd instead of Ctrl on macOS
`;

const FILTERS = [
  { name: 'Notes', extensions: ['md', 'markdown', 'txt'] },
  { name: 'Markdown', extensions: ['md', 'markdown'] },
  { name: 'Text', extensions: ['txt'] },
];

export type Status = { kind: 'info' | 'error'; message: string };
export type Heading = { level: number; title: string; line: number };

export const folder = signal<string | null>(null);
export const entries = signal<DirEntry[]>([]);
/** null until the note is saved */
export const path = signal<string | null>(null);
export const text = signal(WELCOME);
/** the text as on disk, for `dirty` */
export const savedText = signal(WELCOME);
export const cursor = signal({ line: 1, col: 1 });
export const status = signal<Status | null>(null);
/** waits for Save / Don't save / Cancel while the note has unsaved changes */
export const pending = signal<(() => Promise<void>) | null>(null);

export const dirty = computed(() => text.value !== savedText.value);
export const name = computed(() => (path.value === null ? 'Untitled' : basename(path.value)));

const encoder = new TextEncoder();

export const stats = computed(() => {
  const t = text.value;
  return {
    lines: t.split('\n').length,
    words: t.match(/\S+/g)?.length ?? 0,
    chars: t.length,
    bytes: encoder.encode(t).length,
  };
});

/** Markdown `#` headings, outside of ``` code blocks */
export const headings = computed(() => {
  const result: Heading[] = [];
  let inCode = false;
  text.value.split('\n').forEach((line, i) => {
    if (line.trimStart().startsWith('```')) {
      inCode = !inCode;
      return;
    }
    const match = inCode ? null : /^(#{1,6})\s(.*)$/.exec(line);
    // without the optional closing #s
    const title = match?.[2].replace(/\s+#+\s*$/, '').trim();
    if (match && title) {
      result.push({ level: match[1].length, title, line: i + 1 });
    }
  });
  return result;
});

let statusTimer: ReturnType<typeof setTimeout> | undefined;

export const setStatus = (kind: Status['kind'], message: string) => {
  clearTimeout(statusTimer);
  status.value = { kind, message };
  statusTimer = setTimeout(() => (status.value = null), kind === 'error' ? 8000 : 3000);
};

/** runs an action, failures (`ApiError` from Crystal) end up in the status bar */
export const run = async (action: () => Promise<void>) => {
  try {
    await action();
  }
  catch (err) {
    setStatus('error', err instanceof Error ? err.message : String(err));
  }
};

/** runs `action` now, or after the user decided about the unsaved changes */
export const guard = (action: () => Promise<void>) => {
  if (dirty.value) {
    pending.value = action;
    return Promise.resolve();
  }
  return run(action);
};

const load = (file: { path: string | null; text: string }) => {
  batch(() => {
    path.value = file.path;
    text.value = file.text;
    savedText.value = file.text;
    cursor.value = { line: 1, col: 1 };
  });
};

export const refreshFolder = () => run(async () => {
  const dir = folder.value;
  entries.value = dir === null ? [] : await listDir(dir);
});

export const openPath = (target: string) => {
  if (target === path.value && !dirty.value) {
    return Promise.resolve();
  }
  return guard(async () => load(await readFile(target)));
};

export const openFile = () => run(async () => {
  const picked = await dialog.open({
    title: 'Open note',
    defaultPath: path.value ?? folder.value ?? undefined,
    filters: FILTERS,
  });
  if (picked?.[0]) {
    await openPath(picked[0]);
  }
});

export const openFolder = () => run(async () => {
  const picked = await dialog.open({
    title: 'Open folder',
    defaultPath: folder.value ?? undefined,
    directory: true,
  });
  if (picked?.[0]) {
    folder.value = picked[0];
    await refreshFolder();
  }
});

export const newNote = () => guard(async () => load({ path: null, text: '' }));

const write = async (target: string) => {
  const snapshot = text.value;
  await writeFile(target, snapshot);
  batch(() => {
    path.value = target;
    savedText.value = snapshot;
  });
  setStatus('info', `Saved ${basename(target)}`);
  if (folder.value !== null) {
    await refreshFolder();
  }
};

/** true when saved, false when cancelled or failed */
export const saveAs = async (): Promise<boolean> => {
  let saved = false;
  await run(async () => {
    const target = await dialog.save({
      title: 'Save note',
      defaultPath: path.value ?? joinPath(folder.value ?? '~', 'Untitled.md'),
      filters: FILTERS,
    });
    if (target !== null) {
      await write(target);
      saved = true;
    }
  });
  return saved;
};

export const save = async (): Promise<boolean> => {
  const target = path.value;
  if (target === null) {
    return saveAs();
  }
  let saved = false;
  await run(async () => {
    await write(target);
    saved = true;
  });
  return saved;
};

/**
 * Closes this window after the user decided about the unsaved changes: the
 * title bar's close button, and the OS's (Alt+F4, Cmd+W, and Cmd+Q for every
 * window) through `onCloseRequest`. The app quits with its last window.
 */
export const closeWindow = () => guard(async () => void await win.close());

/**
 * Opens another window with an empty note. The label names the file its
 * placement is kept in, so it takes the lowest free one: a window opened later
 * comes back where that one was.
 */
export const newWindow = () => run(async () => {
  const open = new Set((await windows.list()).map(w => w.label));
  let n = 2;
  while (open.has(`notes-${n}`)) {
    n += 1;
  }
  await windows.open(`notes-${n}`);
});

/** answers the unsaved changes banner, saving can still fail or be cancelled */
export const resolvePending = async (choice: 'save' | 'discard' | 'cancel') => {
  const action = pending.value;
  pending.value = null;
  if (!action || choice === 'cancel' || (choice === 'save' && !(await save()))) {
    return;
  }
  await run(action);
};
