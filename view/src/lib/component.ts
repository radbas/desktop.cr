import type { Children, Component, Vnode, VnodeDOM } from 'mithril';
import m from 'mithril/hyperscript';

// biome-ignore lint: does not matter
type ComponentScope<P = any> = {
  removeFuncs: Array<(vnode: VnodeDOM<P>) => void>;
  createFuncs: Array<(vnode: VnodeDOM<P>) => void>;
  beforeRemoveFuncs: Array<(vnode: VnodeDOM<P>) => Promise<void> | void>;
};

type ComponentView<P> = (vnode: Vnode<P>) => Children;
type ComponentFactory<P> = (vnode: Vnode<P>) => ComponentView<P>;
type ComponentState<P> = {
  __view: ComponentView<P>;
  __scope: ComponentScope<P>;
};

let __currentComponentScope: ComponentScope | null = null;

const createScope = <P>(): ComponentScope<P> => ({
  removeFuncs: [],
  createFuncs: [],
  beforeRemoveFuncs: [],
});

const getCurrentScope = (): ComponentScope => {
  if (!__currentComponentScope) {
    throw new Error('not in component scope');
  }
  return __currentComponentScope;
};

export function onRemove<P>(fn: (vnode: VnodeDOM<P>) => void) {
  getCurrentScope().removeFuncs.push(fn);
}

export function onCreate<P>(fn: (vnode: VnodeDOM<P>) => void) {
  getCurrentScope().createFuncs.push(fn);
}

export function onBeforeRemove<P>(
  fn: (vnode: VnodeDOM<P>) => Promise<void> | void,
) {
  getCurrentScope().beforeRemoveFuncs.push(fn);
}

export const h = m;

export function component<P>(factory: ComponentFactory<P>): Component<P> {
  return {
    oninit(vnode: Vnode<P, ComponentState<P>>) {
      const scope = createScope<P>();
      __currentComponentScope = scope;
      try {
        vnode.state.__view = factory(vnode);
      }
      finally {
        __currentComponentScope = null;
      }
      vnode.state.__scope = scope;
    },
    oncreate(vnode: VnodeDOM<P, ComponentState<P>>) {
      const { createFuncs } = vnode.state.__scope;
      for (let i = 0; i < createFuncs.length; i++) {
        createFuncs[i](vnode);
      }
    },
    async onbeforeremove(vnode: VnodeDOM<P, ComponentState<P>>): Promise<void> {
      const { beforeRemoveFuncs } = vnode.state.__scope;
      await Promise.allSettled(beforeRemoveFuncs.map(fn => fn(vnode)));
    },
    onremove(vnode: VnodeDOM<P, ComponentState<P>>) {
      const { removeFuncs } = vnode.state.__scope;
      for (let i = removeFuncs.length - 1; i >= 0; i--) {
        removeFuncs[i](vnode);
      }
    },
    view(vnode: Vnode<P, ComponentState<P>>) {
      return vnode.state.__view(vnode);
    },
  } as const;
}
