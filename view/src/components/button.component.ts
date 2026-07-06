import { component, h } from '../lib/component';

export const Button = component<{
  onClick?: (e: MouseEvent) => void;
}>(() => {
  return ({ attrs, children }) =>
    h(
      'button',
      {
        type: 'button',
        onclick: attrs.onClick,
      },
      children,
    );
});
