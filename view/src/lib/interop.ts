import type { ReadonlySignal } from '@preact/signals-core';
import type { MonoTypeOperatorFunction } from 'rxjs';
import { signal } from '@preact/signals-core';
import { Observable, takeUntil } from 'rxjs';
import { onRemove } from './component';

export function fromObservable<T>(
  obs: Observable<T>,
  initalValue: T,
): ReadonlySignal<T>;
export function fromObservable<T>(
  obs: Observable<T | undefined>,
): ReadonlySignal<T | undefined>;
export function fromObservable<T>(
  obs: Observable<T | undefined>,
  initalValue: T | undefined = undefined,
): ReadonlySignal<T | undefined> {
  const sig = signal<T | undefined>(initalValue);
  const sub = obs.subscribe(v => (sig.value = v));
  onRemove(() => sub.unsubscribe());
  return sig;
}

export function takeUntilRemoved<T>(): MonoTypeOperatorFunction<T> {
  const destroyed$ = new Observable<void>((subscriber) => {
    onRemove(() => subscriber.next());
  });

  return source => source.pipe(takeUntil(destroyed$));
}
