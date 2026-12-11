import { effect, signal } from '@preact/signals-core';
import { onTopic, onWindowEvent, publish, win, windows } from '@radbas/desktop';
import { dirty, name, run, stats } from './notes';

// The note stats widget: a small window above every other one, with no
// native buttons, moved by its handle (`fixedSize`, `onTop`, see
// components/widget/). The Notes window focused last sends it the stats of
// its note, over topics.

export const WIDGET = 'widget';
/** the widget's page, see main.ts */
export const WIDGET_ROUTE = '#/widget';

export type NoteStats = { name: string; dirty: boolean; words: number; lines: number; chars: number };

/** Notes → widget: the active note changed */
const STATS = 'note/stats';
/** widget → Notes: the widget's page is there, send the stats */
const READY = 'widget/ready';

/** whether the widget is open, for the toolbar */
export const widgetOpen = signal(false);

/** opens the widget, or closes it */
export const toggleWidget = () => run(async () => {
  if ((await windows.list()).some(w => w.label === WIDGET)) {
    await windows.close(WIDGET);
    return;
  }
  await windows.open(WIDGET, {
    path: `index.html${WIDGET_ROUTE}`,
    title: 'Note stats',
    size: [240, 96],
    frameless: true,
    // no resizing or maximizing, and no native buttons on any platform
    fixedSize: true,
    // above other apps' windows too
    onTop: true,
    // the app asks every page before closing (`confirm_close` in src/main.cr),
    // the widget has nothing to ask about
    confirmClose: false,
  });
});

/**
 * In a Notes window: sends the note's stats to the widget while this window
 * is the Notes window focused last. Returns the cleanup function.
 */
export const shareStats = () => {
  const active = signal(document.hasFocus());
  const current = (): NoteStats => {
    const { words, lines, chars } = stats.value;
    return { name: name.value, dirty: dirty.value, words, lines, chars };
  };
  const send = (data: NoteStats) => void publish(STATS, data).catch(console.error);

  const stops = [
    // on every change while active, and when it becomes active
    effect(() => {
      if (active.value) {
        send(current());
      }
    }),
    onTopic(READY, () => {
      if (active.peek()) {
        send(current());
      }
    }),
    onWindowEvent(({ kind, label }) => {
      if (label === WIDGET) {
        widgetOpen.value = kind !== 'closed';
      }
      else if (kind === 'focused') {
        active.value = label === win.label;
      }
    }),
  ];
  windows.list().then(open => (widgetOpen.value = open.some(w => w.label === WIDGET)), console.error);
  return () => stops.forEach(stop => stop());
};

/**
 * In the widget: the stats the active Notes window sends, null until the
 * first. The widget closes once no Notes window is left, it doesn't keep the
 * app running. Returns the signal and the cleanup function.
 */
export const followStats = () => {
  const received = signal<NoteStats | null>(null);
  const stops = [
    onTopic<NoteStats>(STATS, data => (received.value = data)),
    onWindowEvent(({ kind }) => {
      if (kind === 'closed') {
        windows.list()
          .then(open => (open.every(w => w.label === WIDGET) ? win.close() : null))
          .catch(console.error);
      }
    }),
  ];
  void publish(READY).catch(console.error);
  return { stats: received, stop: () => stops.forEach(stop => stop()) };
};
