import { Observable } from 'rxjs';

export const message$ = new Observable<[string, any]>((sub) => {
  window.__message = (topic: string, data: any) => {
    sub.next([topic, data]);
  };
});
