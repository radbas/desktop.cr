import type { IconNode, SVGProps } from 'lucide';
import { component, h } from '../lib/component';

const defaultAttributes: SVGProps = {
  'xmlns': 'http://www.w3.org/2000/svg',
  'width': 24,
  'height': 24,
  'viewBox': '0 0 24 24',
  'fill': 'none',
  'stroke': 'currentColor',
  'stroke-width': 2,
  'stroke-linecap': 'round',
  'stroke-linejoin': 'round',
} as const;

export const Icon = component<{
  node: IconNode;
  size?: number;
  color?: string;
}>(() => {
  return ({ attrs }) => {
    const { node, size, color } = attrs;

    const svgAttr = {
      ...defaultAttributes,
      width: size ?? 24,
      height: size ?? 24,
      stroke: color ?? 'currentColor',
    };

    return h(
      'svg',
      svgAttr,
      node.map(([tag, attr]) => h(tag, { ...attr })),
    );
  };
});
