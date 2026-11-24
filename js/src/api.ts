import { version } from '../package.json';
import './globals.ts';

export class ApiError extends Error {
  override name = 'ApiError';
}

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null;

/** what `call()` sends as raw bytes: a `Bytes` payload in Crystal (for a `Blob`, pass `await blob.arrayBuffer()`) */
export type Binary = ArrayBuffer | ArrayBufferView;

export type CallOptions<M = unknown> = {
  /** gets what the handler sends with `call.emit`, in order and before the result */
  onMessage?: (data: M) => void;
  /** aborting rejects the call with `signal.reason`; the handler sees `call.cancelled?` */
  signal?: AbortSignal;
};

/**
 * Calls a handler registered with `App#handle` (or `Api#handle`).
 * Rejects with `ApiError` when the handler fails.
 *
 * The payload goes as JSON; an `ArrayBuffer` or typed array goes as
 * raw bytes (a `Bytes` handler). A handler that returns `Bytes` resolves to
 * an `ArrayBuffer`. Large and binary calls go over `fetch`, without base64,
 * except on the dev server.
 */
export const call = async <R = unknown, M = unknown>(
  action: string,
  payload?: unknown,
  options: CallOptions<M> = {},
): Promise<R> => {
  try {
    return await __call(action, payload, options as CallOptions) as R;
  }
  catch (err) {
    // an abort keeps its reason (an `AbortError` by default)
    if (options.signal?.aborted && err === options.signal.reason) {
      throw err;
    }
    // a handler's error, `{ error: true, message }`
    if (isObject(err) && err.error === true) {
      throw new ApiError(String(err.message));
    }
    throw new ApiError(err instanceof Error ? err.message : String(err));
  }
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

const stateListeners = new Set<(state: WindowState) => void>();
let lastState: WindowState | undefined;
let resizeTimer: ReturnType<typeof setTimeout>;

const updateState = async () => {
  const state = await win.state();
  if (state.maximized === lastState?.maximized && state.frameless === lastState.frameless) {
    return;
  }
  lastState = state;
  stateListeners.forEach(listener => listener(state));
};

/**
 * Calls `listener` with the window state and again when it changes, also
 * after the OS maximized or restored the window (snapping, shortcuts). Both
 * resize the page, so the state is fetched again on every `resize`.
 */
export const onWindowState = (listener: (state: WindowState) => void) => {
  if (stateListeners.size === 0) {
    window.addEventListener('resize', () => {
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(updateState, 50);
    });
    updateState();
  }
  else if (lastState) {
    listener(lastState);
  }
  stateListeners.add(listener);
  return () => stateListeners.delete(listener);
};

// the wire format (`__call`, `__message`) has to match the shard
if (typeof window.__radbasView === 'string' && window.__radbasView !== version) {
  const message = `@radbas/view ${version} runs against the radbas-view shard ${window.__radbasView}, use the same version for both`;
  console.warn(message);
  log('warn', message);
}
