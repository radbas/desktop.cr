import { defineConfig } from 'vite';
import { bootstrap } from './src/bootstrap.ts';

const ENTRY_TAG = '<script type="module" src="/src/main.ts"></script>';

const sha256 = async (text: string) => {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(hash)));
};

// build only, the dev server needs inline scripts and a websocket.
// script: the inlined bootstrap (by hash) and the app.js it imports from a blob,
// style: style.css is injected as <style>, Mithril sets style attributes.
const csp = async (script: string) => [
  `default-src 'none'`,
  `script-src 'sha256-${await sha256(script)}' blob:`,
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
      async generateBundle() {
        // index.html is still the dev server entry, swap its entry script for the bootstrap
        const html = await this.fs.readFile(`${root}/index.html`, { encoding: 'utf8' });
        if (!html.includes(ENTRY_TAG)) {
          this.error(`index.html must contain ${ENTRY_TAG}`);
        }
        const script = `(${bootstrap.toString()})();`;
        const meta = `<meta http-equiv="Content-Security-Policy" content="${await csp(script)}">`;
        this.emitFile({
          type: 'asset',
          fileName: 'index.html',
          source: html.replace(ENTRY_TAG, () => `${meta}\n  <script>${script}</script>`),
        });
      },
    },
  ],
});
