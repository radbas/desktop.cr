# Pushing data to the page

Handlers answer the page. To send something the page didn't ask for, such as a clock tick, a file watcher event or
a change made in another window, publish it to a topic.

## Publish from Crystal

```crystal
app.publish("saved", {id: 1})          # every window
app.window("main").try &.publish("saved", {id: 1})  # one window
call.window.publish("saved", {id: 1})  # the window that called, in a handler
```

```ts
import { onTopic } from '@radbas/desktop';

const stop = onTopic<{ id: number }>('saved', data => console.log(data.id));
stop(); // unsubscribe
```

`onAnyTopic((topic, data) => ...)` gets every publish to this window.

`publish` is thread safe, so async handlers and background threads can use it. Messages arrive in order. What a
handler publishes arrives before its result. Once a window has closed, anything sent to it (publishes, results of
its calls) is dropped.

## Background work

`run` blocks the main thread inside C, so a plain `spawn` doesn't run while the app runs. Background work needs its
own execution context. Start it in `on_start`:

```crystal
app.on_start do
  Fiber::ExecutionContext::Isolated.new("clock") do
    loop do
      sleep 1.second
      app.publish("time", Time.utc.to_s("%H:%M:%S")) # onTopic('time', ...) in every window
    end
  end
end
```

A background thread must not touch a window directly. To do UI work from it, such as opening a window, hand it to
the UI thread with `app.dispatch { ... }`.

## Publish from the page

Pages can publish to each other through the app, without a handler of their own:

```ts
import { publish, publishTo } from '@radbas/desktop';

await publish('theme', 'dark');            // every window, this one included
await publishTo('main', 'saved', { id: 1 }); // only window 'main'
```

## Window events

The app publishes `window/opened`, `window/closed` and `window/focused` to every window. Use
`onWindowEvent` rather than the topics, see [Multiple windows](multiple-windows.md#window-events).

## With RxJS

There are no dependencies, so wrap the subscriptions yourself:

```ts
const time$ = new Observable<string>(s => onTopic<string>('time', v => s.next(v)));
```

## See also

- [Calling Crystal](calling-crystal.md#progress-and-cancelling): `call.emit` for messages that belong to one call
- [Wire format](reference/wire-format.md#messages-and-batches): how messages and replies are ordered
