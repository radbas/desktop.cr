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
   * `{ 'img-src': 'data: blob: https:' }`. `script-src` keeps `'self'` and
   * the hashes of the bootstrap and app.js, a value given here is added to them.
   */
  csp?: Record<string, string>;
};

const sha256 = async (text: string) => {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(hash)));
};

// The Crystal side must match these tags exactly (`WebView::STYLE_TAG`, `SCRIPT_TAG`)
const STYLE_TAG = '<link rel="stylesheet" href="./style.css">';
const SCRIPT_TAG = '<script type="module" src="./app.js"></script>';

// script: app.js from the page's own origin, or, where the web view can't
// serve files, the inlined bootstrap and the app.js it inserts, by their hashes.
// style: style.css from the page's origin or injected as <style> by the
// bootstrap, and frameworks set style attributes.
// No remote scripts, styles, images or requests.
const DEFAULT_CSP: Record<string, string> = {
  'default-src': `'none'`,
  'script-src': '',
  'style-src': `'self' 'unsafe-inline'`,
  'img-src': 'data: blob:',
  'font-src': 'data:',
  'form-action': `'none'`,
  'base-uri': `'none'`,
};

const cspHeader = (scriptHashes: string[], overrides: Record<string, string>) => {
  const directives = { ...DEFAULT_CSP, ...overrides };
  directives['script-src'] = [
    `'self'`,
    ...scriptHashes.map(hash => `'sha256-${hash}'`),
    overrides['script-src'] ?? '',
  ].join(' ').trim();
  return Object.entries(directives).map(([name, value]) => `${name} ${value}`.trim()).join('; ');
};

/**
 * Builds the page so the Crystal side can embed it (`RadbasView.embed_page`):
 * `index.html` linking a single `style.css` and `app.js`, all other assets
 * inlined as data URLs, and a Content-Security-Policy that only allows these.
 * The web view serves them from the page's own origin; where it can't (the
 * platforms still on the webview shard), the Crystal side puts `bootstrap.js`
 * in place of both tags, which loads them via `fs/load_file`. Build only, the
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
        // the bootstrap can only load app.js and style.css, images and fonts
        // have to be data URLs, whatever their size
        assetsInlineLimit: () => true,
        rollupOptions: {
          // build from the entry, not index.html, so Vite doesn't inject its
          // own <script src> / <link> tags, the plugin writes them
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
        // index.html is still the dev server entry, swap its entry script for the built files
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
          source: html.replace(entryTag, () => `${meta}\n  ${STYLE_TAG}\n  ${SCRIPT_TAG}`),
        });
        this.emitFile({ type: 'asset', fileName: 'bootstrap.js', source: script });
      },
    },
  };
};
