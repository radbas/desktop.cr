import { version } from '../package.json';
import { log } from './log.ts';
import './globals.ts';

// the wire format (`__call`, `__message`) has to match the shard
if (typeof window.__radbasDesktop === 'string' && window.__radbasDesktop !== version) {
  const message = `@radbas/desktop ${version} runs against the radbas-desktop shard ${window.__radbasDesktop}, use the same version for both`;
  console.warn(message);
  log('warn', message);
}
