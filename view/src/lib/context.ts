import { Component } from 'mithril';
import { component } from './component';

export type Context<T> = Readonly<{
  id: symbol,
  Provider: Component<{
    value: T,
  }>,
}>;

let __currentContextValues: Record<symbol, any> = {};

export function createContext<T>(): Context<T> {
  const context: Context<T> = {
    id: Symbol(),
    Provider: component<{
      value: T,
    }>(() => {
      return ({ attrs, children }) => {
        const oldValue = __currentContextValues;
        try {
          __currentContextValues = {
            ...oldValue,
            [context.id]: attrs.value,
          }
          console.log(__currentContextValues);
          return children;
        }
        finally {
          __currentContextValues = oldValue;
        }
      };
    }),
  } as const;
  return context;
};

export function useContext<T>(context: Context<T>): T {
  const value = __currentContextValues[context.id];
  if (!value) {
    throw new Error('context not found');
  }
  return value;
};
