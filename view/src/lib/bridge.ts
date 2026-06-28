import { Observable } from 'rxjs';

export const message$ = new Observable<[string, unknown]>((sub) => {
  window.__message = (topic: string, data: unknown) => {
    sub.next([topic, data]);
  };
});
