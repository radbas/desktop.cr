import type { Plugin } from 'vite';

export type RadbasDesktopOptions = {
  /**
   * Content-Security-Policy directives to add or replace, e.g.
   * `{ 'img-src': "'self' data: blob: https:" }`. Replaces the default of that directive.
   * `connect-src` always keeps `'self'`: calls to Crystal use `fetch`.
   */
  csp?: Record<string, string>;
};

// The web view serves the build output from the app's own origin, so
// everything the build emits is 'self'. Vite inlines small assets as data
// URLs, and frameworks set style attributes. No remote scripts, styles,
// images or requests.
const DEFAULT_CSP: Record<string, string> = {
  'default-src': `'none'`,
  'script-src': `'self'`,
  'style-src': `'self' 'unsafe-inline'`,
  'img-src': `'self' data: blob:`,
  'font-src': `'self' data:`,
  'media-src': `'self' data: blob:`,
  'connect-src': `'self'`,
  'worker-src': `'self'`,
  'form-action': `'none'`,
  'base-uri': `'none'`,
};

// large and binary calls are `fetch` requests to the app's own origin
const withSelf = (sources: string) => {
  const list = sources.split(/\s+/).filter(source => source !== '' && source !== `'none'`);
  return (list.includes(`'self'`) ? list : [`'self'`, ...list]).join(' ');
};

const cspHeader = (overrides: Record<string, string>) => {
  const directives = { ...DEFAULT_CSP, ...overrides };
  directives['connect-src'] = withSelf(directives['connect-src'] ?? '');
  return Object.entries(directives)
    .map(([name, value]) => `${name} ${value}`.trim())
    .join('; ');
};

const escapeAttr = (value: string) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

const CHARSET = /<meta\s+charset=[^>]*>/i;

/**
 * Adds a Content-Security-Policy to the built `index.html`, which the Crystal
 * side embeds with everything else in the build output
 * (`Radbas::Desktop.embed_page`) and serves from the app's own origin. The build
 * itself is Vite's own (code splitting, assets as files). Build only, the dev
 * server stays as it is (it needs inline scripts and a websocket).
 */
export const radbasDesktop = (options: RadbasDesktopOptions = {}): Plugin => ({
  name: 'radbas-desktop',
  apply: 'build',
  transformIndexHtml: {
    order: 'post',
    handler: (html) => {
      // before any script or stylesheet (a CSP in a <meta> only covers what
      // follows it), but after the charset, which has to be in the first 1024 bytes
      const meta = `<meta http-equiv="Content-Security-Policy" content="${escapeAttr(cspHeader(options.csp ?? {}))}">`;
      if (CHARSET.test(html)) {
        return html.replace(CHARSET, charset => `${charset}\n  ${meta}`);
      }
      return html.replace(/<head(?:\s[^>]*)?>/i, head => `${head}\n  ${meta}`);
    },
  },
});
