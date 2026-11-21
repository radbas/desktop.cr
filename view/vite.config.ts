import { defineConfig } from 'vite';
import { bootstrap } from './src/bootstrap.ts';

const ENTRY_TAG = '<script type="module" src="/src/main.ts"></script>';

const sha256 = async (text: string) => {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(hash)));
};

// build only, the dev server needs inline scripts and a websocket.
// script: the inlined bootstrap and the app.js it inserts, by their hashes,
// style: style.css is injected as <style>, Mithril sets style attributes.
const csp = (scriptHashes: string[]) => [
  `default-src 'none'`,
  `script-src ${scriptHashes.map(hash => `'sha256-${hash}'`).join(' ')}`,
  `style-src 'unsafe-inline'`,
  `img-src data: blob:`,
  `font-src data:`,
  `form-action 'none'`,
  `base-uri 'none'`,
].join('; ');

let root = '.';

export default defineConfig({
  build: {
    cssCodeSplit: false,
    // the page can only load app.js and style.css (see bootstrap.ts), images and
    // fonts have to be data URLs, whatever their size
    assetsInlineLimit: () => true,
    rollupOptions: {
      // build from main.ts, not index.html, so Vite doesn't inject
      // <script src> / <link> tags that can't load under `view.html`
      input: 'src/main.ts',
      output: {
        codeSplitting: false,
        entryFileNames: 'app.js',
        assetFileNames: () => {
          return '[name][extname]';
        },
      },
    },
  },
  plugins: [
    {
      name: 'webview-index-html',
      apply: 'build',
      configResolved(config) {
        root = config.root;
      },
      async generateBundle(_options, bundle) {
        // index.html is still the dev server entry, swap its entry script for the bootstrap
        const html = await this.fs.readFile(`${root}/index.html`, { encoding: 'utf8' });
        if (!html.includes(ENTRY_TAG)) {
          this.error(`index.html must contain ${ENTRY_TAG}`);
        }
        const extra = Object.keys(bundle).filter(name => name !== 'app.js' && name !== 'style.css');
        if (extra.length > 0) {
          this.error(`only app.js and style.css can be loaded, also emitted: ${extra.join(', ')}`);
        }
        const app = bundle['app.js'];
        if (app?.type !== 'chunk') {
          this.error('app.js missing from the bundle');
        }
        const script = `(${bootstrap.toString()})();`;
        const hashes = await Promise.all([script, app.code].map(sha256));
        const meta = `<meta http-equiv="Content-Security-Policy" content="${csp(hashes)}">`;
        this.emitFile({
          type: 'asset',
          fileName: 'index.html',
          source: html.replace(ENTRY_TAG, () => `${meta}\n  <script>${script}</script>`),
        });
      },
    },
  ],
});
