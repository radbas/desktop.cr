import { component, h } from '../lib/component';

export const Text = component<{
  text: string,
}>(() => {
  return ({ attrs }) => {
    return h('span', attrs.text);
  }
});
