import { component, h } from '../lib/component';
import styles from './button.module.css';

export const Button = component<{
  onClick?: (e: MouseEvent) => void;
  title?: string;
  disabled?: boolean;
  /** a toggle that is on */
  pressed?: boolean;
  /** no background until hovered */
  ghost?: boolean;
  class?: string;
}>(() => {
  return ({ attrs, children }) =>
    h(
      'button',
      {
        'type': 'button',
        'class': [styles.button, attrs.ghost && styles.ghost, attrs.class].filter(Boolean).join(' '),
        'title': attrs.title,
        'disabled': attrs.disabled,
        'aria-pressed': attrs.pressed === undefined ? undefined : String(attrs.pressed),
        'onclick': attrs.onClick,
      },
      children,
    );
});
