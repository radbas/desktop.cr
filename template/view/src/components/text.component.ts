import { component, h } from '../lib/component';

export const Text = component<{
  text: string;
}>(() => {
  return ({ attrs }) => h('span', attrs.text);
});
