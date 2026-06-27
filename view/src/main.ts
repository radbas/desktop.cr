import { mount } from './lib/mount';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';
import { App } from './components/app.component';
import { disableContextMenu, disableHotkeys } from './lib/window';

disableHotkeys();
disableContextMenu();

(async () => {
  // load styles
  if (import.meta.env.PROD) {
    const css = await __call<string, { data: string; type: string }>(
      'fs/load_file',
      'style.css',
    );
    const style = document.createElement('style');
    style.innerHTML = css.data;
    document.head.appendChild(style);
  }

  // mount app
  mount(document.body, App, {});
})();
