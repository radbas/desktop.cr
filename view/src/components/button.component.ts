import { component, h } from '../lib/component';

export const Button = component<{
  text: string,
  click?: (e: MouseEvent) => void,
}>((vnode) => {
  return ({ attrs }) => {
    return h('button', { type: 'button', onclick: attrs.click }, attrs.text);
  }
});
