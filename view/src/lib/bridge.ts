import type { Observable } from 'rxjs';
import { filter, map, Subject } from 'rxjs';

const messages = new Subject<[string, unknown]>();

// installed once at import, shared by all subscribers
window.__message = (topic, data) => messages.next([topic, data]);

/** all messages sent with `AppApi#publish` */
export const message$: Observable<[string, unknown]> = messages.asObservable();

/** payloads of one `AppApi#publish` topic */
export const topic$ = <T>(name: string): Observable<T> =>
  message$.pipe(
    filter(([topic]) => topic === name),
    map(([, data]) => data as T),
  );
