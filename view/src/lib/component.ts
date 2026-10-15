import type { Children, ClosureComponent, Component, Vnode, VnodeDOM } from 'mithril';
import { untracked } from '@preact/signals-core';

export { default as h } from 'mithril/hyperscript';

type Hook<P = any> = (vnode: VnodeDOM<P>) => void;
type AsyncHook<P = any> = (vnode: VnodeDOM<P>) => Promise<void> | void;

type ComponentScope = {
  removeFuncs: Hook[];
  createFuncs: Hook[];
  beforeRemoveFuncs: AsyncHook[];
};

type ComponentView<P> = (vnode: Vnode<P>) => Children;
type ComponentFactory<P> = (vnode: Vnode<P>) => ComponentView<P>;

let __currentComponentScope: ComponentScope | null = null;

const createScope = (): ComponentScope => ({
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

const runHooks = (fns: Hook[], vnode: VnodeDOM<any>) => {
  untracked(() => {
    for (let i = 0; i < fns.length; i++) {
      try {
        fns[i](vnode);
      }
      catch (err) {
        console.error(err);
      }
    }
  });
};

export function onRemove<P>(fn: Hook<P>) {
  getCurrentScope().removeFuncs.push(fn);
}

export function onCreate<P>(fn: Hook<P>) {
  getCurrentScope().createFuncs.push(fn);
}

/**
 * Delays DOM removal until `fn` settles. Like Mithril's `onbeforeremove`, this
 * only fires on the root of the removed subtree, not on nested components.
 */
export function onBeforeRemove<P>(fn: AsyncHook<P>) {
  getCurrentScope().beforeRemoveFuncs.push(fn);
}

export function component<P>(factory: ComponentFactory<P>): ClosureComponent<P> {
  return (initialVnode) => {
    const scope = createScope();
    const prevScope = __currentComponentScope;
    __currentComponentScope = scope;
    let view: ComponentView<P>;
    try {
      // setup runs inside mount()'s render effect, don't let it subscribe
      view = untracked(() => factory(initialVnode));
    }
    finally {
      __currentComponentScope = prevScope;
    }

    // only define hooks that were registered: a defined onbeforeremove that
    // returns a promise makes Mithril defer removal of the whole subtree
    const { createFuncs, beforeRemoveFuncs, removeFuncs } = scope;
    const instance: Component<P> = { view };
    if (createFuncs.length > 0) {
      instance.oncreate = vnode => runHooks(createFuncs, vnode);
    }
    if (beforeRemoveFuncs.length > 0) {
      instance.onbeforeremove = async (vnode) => {
        const results = await Promise.allSettled(
          beforeRemoveFuncs.map(async fn => fn(vnode)),
        );
        for (const result of results) {
          if (result.status === 'rejected') {
            console.error(result.reason);
          }
        }
      };
    }
    if (removeFuncs.length > 0) {
      removeFuncs.reverse();
      instance.onremove = vnode => runHooks(removeFuncs, vnode);
    }
    return instance;
  };
}
