import { signal } from '@preact/signals-core';
import type { FactoryComponent } from 'mithril';
import m from 'mithril/hyperscript';

export const AppComponent: FactoryComponent = () => {
  const count = signal(0);

  return {
    view: () => {
      return m(
        'div',
        m('h1', 'Hello World!'),
        m('p', 'Count: ', count.value),
        m(
          'button',
          { type: 'button', onclick: () => count.value-- },
          'Decrement',
        ),
        m(
          'button',
          { type: 'button', onclick: () => count.value++ },
          'Increment',
        ),
      );
    },
  };
};
