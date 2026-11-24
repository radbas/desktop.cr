import { call } from './call.ts';

/** opens an http(s) or mailto URL in the system browser / mail client */
export const openUrl = (url: string) => call<null>('shell/open_url', url);

/** writes to the app log file (see `App#state_dir`), never rejects */
export const log = (level: 'debug' | 'info' | 'warn' | 'error', message: string) =>
  call<null>('log', { level, message }).catch(() => {});
