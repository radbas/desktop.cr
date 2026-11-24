import { call } from './call.ts';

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
