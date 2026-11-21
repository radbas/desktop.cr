import { installDefaults } from '@radbas/view';
import { App } from './components/app.component';
import { mount } from './lib/mount';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';

const start = () => {
  installDefaults();
  mount(document.body, App, {});
};

if (import.meta.env.DEV) {
  // no webview in the browser, fake the Crystal side first
  import('@radbas/view/dev-bridge').then(start, console.error);
}
else {
  start();
}
