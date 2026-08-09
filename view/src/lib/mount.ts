import type { Attributes, ComponentTypes } from 'mithril';
import { effect } from '@preact/signals-core';
import m from 'mithril/hyperscript';
import render from 'mithril/render';

export const mount = <A = Attributes>(
  el: HTMLElement,
  component: ComponentTypes<A>,
  attrs: A,
) => {
  return effect(() => {
    // console.time('render');
    // @ts-expect-error wrong types
    render(el, m(component, attrs));
    // console.timeEnd('render');

    // return () => {
    //   console.log('dispose');
    // };
  });
};
