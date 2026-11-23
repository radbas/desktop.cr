import { debounceTime, distinctUntilChanged, fromEvent, shareReplay, startWith, switchMap } from 'rxjs';
import { VERSION } from './version.ts';
import './globals.ts';

export class ApiError extends Error {
  override name = 'ApiError';
}

type Pending = {
  resolve: (value: unknown) => void;
  reject: (reason: unknown) => void;
};

let lastId = 0;
const pending = new Map<number, Pending>();

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null;

const settle = (id: number, result: unknown) => {
  const call = pending.get(id);
  if (!call) {
    return;
  }
  pending.delete(id);
  if (isObject(result) && result.error === true) {
    call.reject(new ApiError(String(result.message)));
  }
  else {
    call.resolve(result);
  }
};

// async handlers answer here, possibly before `__call` itself resolved
window.__settle = settle;

/**
 * Calls a handler registered with `App#handle` (or `Api#handle`).
 * Rejects with `ApiError` when the handler fails.
 */
export const call = <R = unknown>(action: string, payload?: unknown): Promise<R> => {
  const id = ++lastId;
  const promise = new Promise<unknown>((resolve, reject) => {
    pending.set(id, { resolve, reject });
  });

  __call(action, payload, id).then(
    (result) => {
      // async handler, result follows via `__settle`
      if (!(isObject(result) && result.__pending === true)) {
        settle(id, result);
      }
    },
    (err: unknown) => settle(id, { error: true, message: String(err) }),
  );

  return promise as Promise<R>;
};

export type Edge = 'n' | 's' | 'e' | 'w' | 'ne' | 'nw' | 'se' | 'sw';

export type WindowState = {
  frameless: boolean;
  maximized: boolean;
  platform: 'windows' | 'macos' | 'linux';
};

export const win = {
  /** start moving the window, call on `pointermove` while pressed */
  drag: () => call<null>('window', 'drag'),
  /** start resizing from an edge, call while pressed */
  resize: (edge: Edge) => call<null>('window', `resize:${edge}`),
  minmax: () => call<null>('window', 'minmax'),
  minimize: () => call<null>('window', 'minimize'),
  maximize: () => call<null>('window', 'maximize'),
  restore: () => call<null>('window', 'restore'),
  close: () => call<null>('window', 'close'),
  state: () => call<WindowState>('window', 'state'),
};

/** opens an http(s) or mailto URL in the system browser / mail client */
export const openUrl = (url: string) => call<null>('shell/open_url', url);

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

/** native file dialogs, they return absolute paths */
export const dialog = {
  /** the chosen files (or folders), null when cancelled */
  open: (options: OpenDialogOptions = {}) => call<string[] | null>('dialog/open', options),
  /** the chosen path, null when cancelled. Asks before overwriting an existing file */
  save: (options: SaveDialogOptions = {}) => call<string | null>('dialog/save', options),
};

/** writes to the app log file (see `App#state_dir`), never rejects */
export const log = (level: 'debug' | 'info' | 'warn' | 'error', message: string) =>
  call<null>('log', { level, message }).catch(() => {});

/**
 * Current window state, also after the OS maximized or restored the window
 * (snapping, shortcuts). Both resize the page, so the state is fetched again
 * on every `resize`.
 */
export const windowState$ = fromEvent(window, 'resize').pipe(
  debounceTime(50),
  startWith(null),
  switchMap(() => win.state()),
  distinctUntilChanged((a, b) => a.maximized === b.maximized && a.frameless === b.frameless),
  shareReplay({ bufferSize: 1, refCount: true }),
);

// the wire format (`__call`, `__settle`, `__message`) has to match the shard
if (typeof window.__radbasView === 'string' && window.__radbasView !== VERSION) {
  const message = `@radbas/view ${VERSION} runs against the radbas-view shard ${window.__radbasView}, use the same version for both`;
  console.warn(message);
  log('warn', message);
}
