import type { IndexHtmlTransformHook } from 'vite';
import { describe, expect, it } from 'vitest';
import { radbasDesktop } from '../src/vite.ts';

const transform = (html: string, options?: Parameters<typeof radbasDesktop>[0]) => {
  const hook = radbasDesktop(options).transformIndexHtml as { handler: IndexHtmlTransformHook };
  return hook.handler.call({} as never, html, {} as never) as string;
};

const csp = (html: string) => /content="([^"]*)"/.exec(html)?.[1].replaceAll('&quot;', '"').replaceAll('&amp;', '&');

describe('radbasDesktop', () => {
  it('only runs for the build', () => {
    expect(radbasDesktop().apply).toBe('build');
  });

  it('puts the CSP right after the charset', () => {
    const html = transform('<html><head><meta charset="UTF-8"><script src="/a.js"></script></head></html>');
    expect(html).toMatch(/<meta charset="UTF-8">\n {2}<meta http-equiv="Content-Security-Policy" content="[^"]+">\s*<script/);
  });

  it('puts it right after <head> without a charset', () => {
    const html = transform('<html><head lang="en"><title>x</title></head></html>');
    expect(html).toMatch(/<head lang="en">\n {2}<meta http-equiv="Content-Security-Policy"/);
  });

  it('allows the page\'s own files and nothing remote by default', () => {
    const policy = csp(transform('<head></head>'));
    expect(policy).toContain(`default-src 'none'`);
    expect(policy).toContain(`script-src 'self'`);
    expect(policy).toContain(`connect-src 'self'`);
  });

  it('replaces a directive, but connect-src always keeps \'self\'', () => {
    const policy = csp(transform('<head></head>', {
      csp: { 'img-src': `'self' https:`, 'connect-src': `'none'`, 'frame-src': `"x"` },
    }));
    expect(policy).toContain(`img-src 'self' https:`);
    expect(policy).toContain(`connect-src 'self'`);
    expect(policy).not.toContain(`connect-src 'none'`);
    expect(policy).toContain(`frame-src "x"`);
  });

  it('keeps https: next to \'self\' in connect-src', () => {
    expect(csp(transform('<head></head>', { csp: { 'connect-src': 'https:' } }))).toContain(`connect-src 'self' https:`);
  });
});
