import { installDefaults, onCloseRequest } from '@radbas/desktop';
import { openUrl } from '@radbas/desktop/shell';
import { App } from './components/app.component';
import { Widget } from './components/widget/widget.component';
import { mount } from './lib/mount';
import { closeWindow } from './state/notes';
import { WIDGET_ROUTE } from './state/widget';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';

const start = () => {
  // links open in the system browser (the shell plugin, see src/main.cr)
  installDefaults({ openUrl });
  // the note stats widget, a window of its own (see state/widget.ts)
  if (location.hash === WIDGET_ROUTE) {
    mount(document.body, Widget, {});
    return;
  }
  // the OS's close button, Alt+F4, Cmd+W, Cmd+Q: ask about unsaved changes
  // first (`confirm_close` in src/main.cr)
  onCloseRequest(closeWindow);
  mount(document.body, App, {});
};

if (import.meta.env.DEV) {
  // no webview in the browser, fake the Crystal side first
  import('@radbas/desktop/dev-bridge').then(start, console.error);
}
else {
  start();
}
