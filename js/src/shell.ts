import { call } from './call.ts';

/**
 * Opens an http(s) or mailto URL in the system browser / mail client. Needs
 * the shell plugin in the app (`app.use(Radbas::Desktop::Shell::Handler.new)`);
 * pass it to `installDefaults({ openUrl })` to open the links the page follows.
 */
export const openUrl = (url: string) => call<null>('shell/open_url', url);
