import { computed, effect, signal } from '@preact/signals-core';

// Sidebar sizes and visibility. Each sidebar hides by itself below a page
// width; toggling it overrides that until the page crosses the width again.

export const SIDEBAR_MIN = 160;
export const SIDEBAR_MAX = 400;
const LEFT_DEFAULT = 220;
const RIGHT_DEFAULT = 240;
const LEFT_AUTO_HIDE = 700;
const RIGHT_AUTO_HIDE = 900;

// storage can be unavailable (opaque origin, private mode), it is a nicety
const load = <T>(key: string, fallback: T): T => {
  try {
    const raw = localStorage.getItem(`layout.${key}`);
    return raw === null ? fallback : JSON.parse(raw) as T;
  }
  catch {
    return fallback;
  }
};

const persist = (key: string, value: unknown) => {
  try {
    localStorage.setItem(`layout.${key}`, JSON.stringify(value));
  }
  catch {
    // see load
  }
};

export const clampWidth = (width: number) => Math.round(Math.min(SIDEBAR_MAX, Math.max(SIDEBAR_MIN, width)));

export const viewport = signal({ width: window.innerWidth, height: window.innerHeight });
window.addEventListener('resize', () => {
  viewport.value = { width: window.innerWidth, height: window.innerHeight };
});

const sidebar = (key: string, defaultWidth: number, autoHideBelow: number) => {
  const width = signal(clampWidth(load(`${key}Width`, defaultWidth)));
  const auto = computed(() => viewport.value.width >= autoHideBelow);
  const choice = signal<boolean | null>(null);
  const open = computed(() => choice.value ?? auto.value);

  effect(() => persist(`${key}Width`, width.value));
  // crossing the width hands control back to the automatic
  effect(() => {
    void auto.value;
    choice.value = null;
  });

  return {
    width,
    open,
    toggle: () => (choice.value = !open.value),
    reset: () => (width.value = defaultWidth),
  };
};

export const left = sidebar('left', LEFT_DEFAULT, LEFT_AUTO_HIDE);
export const right = sidebar('right', RIGHT_DEFAULT, RIGHT_AUTO_HIDE);

export const wrap = signal(load('wrap', true));
effect(() => persist('wrap', wrap.value));
