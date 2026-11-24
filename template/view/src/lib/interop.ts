import type { ReadonlySignal } from '@preact/signals-core';
import { signal } from '@preact/signals-core';
import { onRemove } from './component';

/** a signal fed by a subscription like `onWindowState`, unsubscribed on remove */
export function fromSubscription<T>(subscribe: (listener: (value: T) => void) => () => void): ReadonlySignal<T | undefined> {
  const sig = signal<T | undefined>(undefined);
  const unsubscribe = subscribe(v => (sig.value = v));
  onRemove(() => unsubscribe());
  return sig;
}
