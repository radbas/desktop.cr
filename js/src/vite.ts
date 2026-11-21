import type { Plugin } from 'vite';
import { bootstrap } from './bootstrap.ts';

export type RadbasViewOptions = {
  /**
   * The page's entry module, as referenced in index.html by
   * `<script type="module" src="...">`. Default `/src/main.ts`.
   */
  entry?: string;
  /**
   * Content-Security-Policy directives to add or replace, e.g.
   * `{ 'img-src': 'data: blob: https:' }`. `script-src` keeps the hashes of
   * the bootstrap and app.js, a value given here is added to them.
   */
  csp?: Record<string, string>;
};

const sha256 = async (text: string) => {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(hash)));
};

// script: the inlined bootstrap and the app.js it inserts, by their hashes,
// style: style.css is injected as <style>, and frameworks set style attributes.
// No remote scripts, styles, images or requests.
const DEFAULT_CSP: Record<string, string> = {
  'default-src': `'none'`,
  'script-src': '',
  'style-src': `'unsafe-inline'`,
  'img-src': 'data: blob:',
  'font-src': 'data:',
  'form-action': `'none'`,
  'base-uri': `'none'`,
};

const cspHeader = (scriptHashes: string[], overrides: Record<string, string>) => {
  const directives = { ...DEFAULT_CSP, ...overrides };
  directives['script-src'] = [
    ...scriptHashes.map(hash => `'sha256-${hash}'`),
    overrides['script-src'] ?? '',
  ].join(' ').trim();
  return Object.entries(directives).map(([name, value]) => `${name} ${value}`.trim()).join('; ');
};

/**
 * Builds the page so the Crystal side can embed it (`RadbasView.embed_page`):
 * a single `app.js` and `style.css`, which the inlined bootstrap in
 * `index.html` loads via `fs/load_file`, all other assets inlined as data URLs,
 * and a Content-Security-Policy that only allows these two. Build only, the
 * dev server stays as it is (it needs inline scripts and a websocket).
 */
export const radbasView = (options: RadbasViewOptions = {}): Plugin => {
  const entry = options.entry ?? '/src/main.ts';
  const entryTag = `<script type="module" src="${entry}"></script>`;
  let root = '.';

  return {
    name: 'radbas-view',
    apply: 'build',
    config: () => ({
      build: {
        cssCodeSplit: false,
        // the page can only load app.js and style.css, images and fonts have
        // to be data URLs, whatever their size
        assetsInlineLimit: () => true,
        rollupOptions: {
          // build from the entry, not index.html, so Vite doesn't inject
          // <script src> / <link> tags that can't load under `view.html`
          input: entry.replace(/^\//, ''),
          output: {
            codeSplitting: false,
            entryFileNames: 'app.js',
            assetFileNames: () => '[name][extname]',
          },
        },
      },
    }),
    configResolved(config) {
      root = config.root;
    },
    generateBundle: {
      // after Vite's own plugins: they still emit style.css and change app.js here
      order: 'post',
      async handler(_options, bundle) {
        // index.html is still the dev server entry, swap its entry script for the bootstrap
        const html = await this.fs.readFile(`${root}/index.html`, { encoding: 'utf8' });
        if (!html.includes(entryTag)) {
          this.error(`index.html must contain ${entryTag}`);
        }
        const extra = Object.keys(bundle).filter(name => name !== 'app.js' && name !== 'style.css');
        if (extra.length > 0) {
          this.error(`only app.js and style.css can be loaded, also emitted: ${extra.join(', ')}`);
        }
        const app = bundle['app.js'];
        if (app?.type !== 'chunk') {
          this.error('app.js missing from the bundle');
        }
        // the Crystal side embeds both, also when the page has no CSS
        if (!bundle['style.css']) {
          this.emitFile({ type: 'asset', fileName: 'style.css', source: '' });
        }
        const script = `(${bootstrap.toString()})();`;
        const hashes = await Promise.all([script, app.code].map(sha256));
        const meta = `<meta http-equiv="Content-Security-Policy" content="${cspHeader(hashes, options.csp ?? {})}">`;
        this.emitFile({
          type: 'asset',
          fileName: 'index.html',
          source: html.replace(entryTag, () => `${meta}\n  <script>${script}</script>`),
        });
      },
    },
  };
};
