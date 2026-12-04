import { call } from './call.ts';

/** writes to the app log file (see `App#state_dir`), never rejects */
export const log = (level: 'debug' | 'info' | 'warn' | 'error', message: string) =>
  call<null>('log', { level, message }).catch(() => {});
