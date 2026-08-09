import { computed, signal } from '@preact/signals-core';
import { ChevronDown } from 'lucide';
import { component, h } from '../lib/component';
import { Button } from './button.component';
import { Icon } from './icon.component';
import { Text } from './text.component';
import { Titlebar } from './titlebar/titlebar.component';

export const App = component(() => {
  const count = signal(0);
  const time = signal('');
  const decValue = computed(() => count.value - 1);
  const incValue = computed(() => count.value + 1);

  //   const time$: Observable<string> = message$.pipe(
  //   filter(([topic,]) => topic === 'time'),
  //   map(([, data]) => data),
  //   tap(v => console.log('tap', v)),
  //   finalize(() => console.log('finalized')),
  // );
  // const timeSig = fromObservable(time$);

  return () =>
    h(
      'div',
      h(Titlebar),
      h('h1', time.value),
      h('p', 'Count: ', count.value),
      h(Icon, { node: ChevronDown }),
      h(
        Button,
        {
          onClick: () => count.value--,
        },
        `Decrement: ${decValue.value}`,
      ),
      h(
        Button,
        {
          onClick: () => count.value++,
        },
        `Increment: ${incValue.value}`,
      ),
      h(
        'div',
        count.value % 2 === 0 ? h(Text, { text: `Even ${count.value}` }) : null,
      ),
    );
});
