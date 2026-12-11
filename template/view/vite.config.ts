import { radbasDesktop } from '@radbas/desktop/vite';
import { defineConfig } from 'vite';

export default defineConfig({
  // builds view/dist for `Radbas::Desktop.embed_page`; the built index.html gets a
  // Content-Security-Policy without remote scripts, styles, images or requests,
  // loosen it with `radbasDesktop({ csp: { 'img-src': 'data: blob: https:' } })`
  plugins: [radbasDesktop()],
});
