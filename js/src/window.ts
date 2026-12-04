import { call } from './call.ts';
import { onAnyTopic, onTopic } from './topics.ts';

export type Edge = 'n' | 's' | 'e' | 'w' | 'ne' | 'nw' | 'se' | 'sw';

export type WindowState = {
  frameless: boolean;
  maximized: boolean;
  platform: 'windows' | 'macos' | 'linux';
};

/** a window as `windows.list()` gives it */
export type WindowInfo = {
  label: string;
  title: string;
  /** the app's window that was focused last */
  focused: boolean;
  /** the label of the window it stays above */
  owner: string | null;
};

/** see `App#open_window`, everything defaults to the options of `App.new` */
export type OpenWindowOptions = {
  /** of the page: `index.html` (default), `index.html#/settings`, `settings.html` */
  path?: string;
  /** the app's name by default */
  title?: string;
  /** of the page, in CSS pixels */
  size?: [width: number, height: number];
  minSize?: [width: number, height: number];
  frameless?: boolean;
  /**
   * can't be resized or maximized, nor made smaller than `size`; frameless,
   * it has no native buttons on any platform (a widget)
   */
  fixedSize?: boolean;
  /** stays above other apps' windows (not on Wayland) */
  onTop?: boolean;
  /**
   * the first click on the window while it isn't focused also reaches the
   * page, e.g. a `data-window-drag` handle drags at once (default `true`;
   * macOS only, elsewhere it always does)
   */
  firstMouse?: boolean;
  /** window and web view background, keep it in sync with the page */
  color?: [r: number, g: number, b: number];
  /** stays above this window (`true`: the calling one) and closes with it */
  owner?: string | true;
  /** close requests ask the page first, see `onCloseRequest` */
  confirmClose?: boolean;
};

export type WindowEvent = {
  kind: 'opened' | 'closed' | 'focused';
  label: string;
};

/** the window this page is in */
export const win = {
  /** the window's label, `'main'` for the one the app opens first */
  label: window.__radbasWindow ?? 'main',
  /** start moving the window, call on `pointermove` while pressed */
  drag: () => call<null>('window', 'drag'),
  /** start resizing from an edge, call while pressed */
  resize: (edge: Edge) => call<null>('window', `resize:${edge}`),
  minmax: () => call<null>('window', 'minmax'),
  minimize: () => call<null>('window', 'minimize'),
  maximize: () => call<null>('window', 'maximize'),
  restore: () => call<null>('window', 'restore'),
  /** closes this window without asking, the app quits once the last one closed */
  close: () => call<null>('window', 'close'),
  state: () => call<WindowState>('window', 'state'),
};

/** the app's windows, by label */
export const windows = {
  /**
   * Opens a window with the page (see `options.path`), or focuses the
   * open window with `label` (letters, digits, `_` and `-`). Resolves to the
   * label once it exists; it shows once its page has loaded.
   */
  open: async (label: string, options: OpenWindowOptions = {}) =>
    (await call<{ label: string }>('window/open', { ...options, label })).label,
  /** asks the window to close like its close button does (this one: closes it) */
  close: (label?: string) => call<null>('window/close', label ?? null),
  focus: (label?: string) => call<null>('window/focus', label ?? null),
  list: () => call<WindowInfo[]>('window/list'),
};

/** sends `data` to `onTopic(topic)` in every window's page, this one included */
export const publish = (topic: string, data?: unknown) =>
  call<null>('window/publish', { topic, data: data ?? null });

/** sends `data` to `onTopic(topic)` in the page of window `label` */
export const publishTo = (label: string, topic: string, data?: unknown) =>
  call<null>('window/publish', { to: label, topic, data: data ?? null });

const windowEvents = new Set<WindowEvent['kind']>(['opened', 'closed', 'focused']);

/**
 * Calls `listener` when a window of the app opened, closed or became the
 * focused one. Returns the unsubscribe function.
 */
export const onWindowEvent = (listener: (event: WindowEvent) => void) =>
  onAnyTopic((topic, data) => {
    const kind = topic.slice('window/'.length) as WindowEvent['kind'];
    if (topic.startsWith('window/') && windowEvents.has(kind)) {
      listener({ kind, label: (data as { label: string }).label });
    }
  });

/**
 * Quits the app: every window is asked to close (with `confirmClose`, its
 * page's `onCloseRequest` decides), the app ends once the last one closed.
 */
export const quit = () => call<null>('app/quit');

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

/**
 * With `confirm_close: true` in `App.new` (or `confirmClose` of
 * `windows.open()`), the close button, Alt+F4, Cmd+W and quitting (Cmd+Q,
 * Dock "Quit", `quit()`) call `handler` instead of closing this window: ask
 * about unsaved changes, then close it with `win.close()`, or don't. The app
 * is told at once that the page is asking; a page that doesn't answer within
 * 2 seconds is closed anyway. Returns the unsubscribe function.
 */
export const onCloseRequest = (handler: () => void) =>
  onTopic('window/close', () => {
    call<null>('window/close_seen').catch(() => {});
    handler();
  });
