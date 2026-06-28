import { component, h } from '../lib/component';

export const Button = component<{
  click?: (e: MouseEvent) => void;
}>(() => {
  return ({ attrs, children }) =>
    h(
      'button',
      {
        type: 'button',
        onclick: attrs.click,
      },
      children,
    );
});
