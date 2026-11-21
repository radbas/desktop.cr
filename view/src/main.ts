import { App } from './components/app.component';
import { mount } from './lib/mount';
import { disableContextMenu, disableDrop, disableHotkeys, forwardErrors, interceptLinks } from './lib/window';
import './lib/api';
import './lib/bridge';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';

const start = () => {
  forwardErrors();
  // debug builds keep F12 and "Inspect" for the dev tools
  if (window.__debug !== true) {
    disableHotkeys();
    disableContextMenu();
  }
  disableDrop();
  interceptLinks();
  mount(document.body, App, {});
};

if (import.meta.env.DEV) {
  // no webview in the browser, fake the Crystal side first
  import('./lib/dev-bridge').then(start, console.error);
}
else {
  start();
}
