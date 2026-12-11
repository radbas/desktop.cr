import { call } from '@radbas/desktop';

// typed wrappers for the `fs/*` handlers in src/main.cr

export type NoteFile = {
  path: string;
  name: string;
  text: string;
};

export type DirEntry = {
  name: string;
  path: string;
};

export const readFile = (path: string) => call<NoteFile>('fs/read', path);

export const writeFile = (path: string, text: string) => call<null>('fs/write', { path, text });

/** the notes (.txt, .md) in a directory, sorted by name */
export const listDir = (dir: string) => call<DirEntry[]>('fs/list', dir);

/** the last part of a path, with `/` or `\` (Windows) as separator */
export const basename = (path: string) => path.split(/[\\/]/).filter(Boolean).pop() ?? path;

export const joinPath = (dir: string, name: string) => {
  const sep = dir.includes('\\') ? '\\' : '/';
  return dir.endsWith(sep) ? dir + name : dir + sep + name;
};
