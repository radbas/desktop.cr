import { App } from './components/app.component';
import { mount } from './lib/mount';
import { disableContextMenu, disableHotkeys } from './lib/window';
import 'the-new-css-reset/css/reset.css';
import './theme.css';
import './global.css';

disableHotkeys();
disableContextMenu();
// mount app
mount(document.body, App, {});
