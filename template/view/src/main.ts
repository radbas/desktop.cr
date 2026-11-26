import { installDefaults, onCloseRequest } from '@radbas/view';
import { App } from './components/app.component';
import { mount } from './lib/mount';
import { quit } from './state/notes';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';

const start = () => {
  installDefaults();
  // the OS's close button, Alt+F4, Cmd+Q: ask about unsaved changes first
  // (`confirm_close` in src/main.cr)
  onCloseRequest(quit);
  mount(document.body, App, {});
};

if (import.meta.env.DEV) {
  // no webview in the browser, fake the Crystal side first
  import('@radbas/view/dev-bridge').then(start, console.error);
}
else {
  start();
}
