import { radbasView } from '@radbas/view/vite';
import { defineConfig } from 'vite';

export default defineConfig({
  // builds view/dist for `RadbasView.embed_page`; the built index.html gets a
  // Content-Security-Policy without remote scripts, styles, images or requests,
  // loosen it with `radbasView({ csp: { 'img-src': 'data: blob: https:' } })`
  plugins: [radbasView()],
});
