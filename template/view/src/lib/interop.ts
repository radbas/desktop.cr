import type { ReadonlySignal } from '@preact/signals-core';
import type { MonoTypeOperatorFunction, Observable } from 'rxjs';
import { signal } from '@preact/signals-core';
import { ReplaySubject, takeUntil } from 'rxjs';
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
  // register eagerly so subscribing outside of setup still works; replay so
  // subscriptions made after removal complete immediately
  const destroyed$ = new ReplaySubject<void>(1);
  onRemove(() => {
    destroyed$.next();
    destroyed$.complete();
  });

  return source => source.pipe(takeUntil(destroyed$));
}
