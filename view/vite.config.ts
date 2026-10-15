import { defineConfig } from 'vite';
import { bootstrap } from './src/bootstrap.ts';

const ENTRY_TAG = '<script type="module" src="/src/main.ts"></script>';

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
        this.emitFile({
          type: 'asset',
          fileName: 'index.html',
          source: html.replace(ENTRY_TAG, () => `<script>(${bootstrap.toString()})();</script>`),
        });
      },
    },
  ],
});
