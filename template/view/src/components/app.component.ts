import { computed, signal } from '@preact/signals-core';
import { dialog } from '@radbas/view';
import { ChevronDown } from 'lucide';
import { component, h } from '../lib/component';
import { Button } from './button.component';
import { Icon } from './icon.component';
import { Text } from './text.component';
import { Titlebar } from './titlebar/titlebar.component';

export const App = component(() => {
  const count = signal(0);
  const time = signal('');
  const files = signal<string[]>([]);
  const decValue = computed(() => count.value - 1);
  const incValue = computed(() => count.value + 1);

  const openFiles = async () => {
    files.value = (await dialog.open({ multiple: true })) ?? [];
  };

  // to receive `api.publish("time", ...)` from Crystal, replace the signal above with:
  // const time = fromObservable(topic$<string>('time'), '');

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
      h(Button, { onClick: () => void openFiles() }, 'Open files…'),
      files.value.map(file => h('p', file)),
      h(
        'div',
        count.value % 2 === 0 ? h(Text, { text: `Even ${count.value}` }) : null,
      ),
    );
});
