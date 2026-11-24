import { version } from '../package.json';
import { log } from './shell.ts';
import './globals.ts';

// the wire format (`__call`, `__message`) has to match the shard
if (typeof window.__radbasView === 'string' && window.__radbasView !== version) {
  const message = `@radbas/view ${version} runs against the radbas-view shard ${window.__radbasView}, use the same version for both`;
  console.warn(message);
  log('warn', message);
}
