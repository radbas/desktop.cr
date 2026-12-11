import { call } from './call.ts';

export type FileFilter = {
  name: string;
  /** without the dot, e.g. `['png', 'jpg']` */
  extensions: string[];
};

export type OpenDialogOptions = {
  title?: string;
  /** a directory to start in, or a file to start next to (`~` works) */
  defaultPath?: string;
  /** macOS has no filter menu, it allows the extensions of all filters */
  filters?: FileFilter[];
  /** allow choosing several */
  multiple?: boolean;
  /** choose folders instead of files */
  directory?: boolean;
};

export type SaveDialogOptions = {
  title?: string;
  /** a directory to start in, or a file: start next to it and suggest its name (`~` works) */
  defaultPath?: string;
  /** macOS has no filter menu, it allows the extensions of all filters */
  filters?: FileFilter[];
};

/**
 * Native file dialogs, they return absolute paths. Needs the dialog plugin in
 * the app (`app.use(Radbas::Desktop::Dialog::Handler.new)`).
 */
export const dialog = {
  /** the chosen files (or folders), null when cancelled */
  open: (options: OpenDialogOptions = {}) => call<string[] | null>('dialog/open', options),
  /** the chosen path, null when cancelled. Asks before overwriting an existing file */
  save: (options: SaveDialogOptions = {}) => call<string | null>('dialog/save', options),
};
