# Calling Crystal from the page

The page calls Crystal with `call(name, payload)`, and a handler registered with `app.handle` answers it. This
guide covers payload types, binary data, errors, where handlers run, and long-running calls.

## A handler

```crystal
app.handle("greet", String) { |name| "hello #{name}" }
```

```ts
import { call } from '@radbas/desktop';

const greeting = await call<string>('greet', 'you');
```

A handler is a block for a payload type: `handle(name, type) { |value| ... }`. The payload is parsed straight into
the type with `type.from_json`. That can be `String`, `Int32`, `Array(Float64)`, a `JSON::Serializable` record,
`JSON::Any` for any JSON, or `Nil` for none. The result goes back with `to_json`. A payload that doesn't fit the type
is answered with an `ApiError` before the block runs.

```crystal
record Point, x : Float64, y : Float64 do
  include JSON::Serializable
end

app.handle("length", Point) { |point| Math.sqrt(point.x ** 2 + point.y ** 2) }
app.handle("inspect", JSON::Any) { |payload| payload.to_pretty_json }
```

Each name has one handler: `handle` raises `ArgumentError` for a name that's taken, including the names of the
[built-in handlers](reference/built-in-handlers.md) and of [plugins](plugins.md). One handler serves every window.

## Binary data

`Bytes` is binary both ways. The block gets the bytes the page sent (an `ArrayBuffer` or typed array), and returning
`Bytes` resolves the page's call to an `ArrayBuffer`. Neither is converted to base64 or JSON.

```crystal
app.handle("read", String, mode: :async) { |path| File.read(path).to_slice }
app.handle("thumbnail", Bytes, mode: :async) { |png| scale(png) }
```

```ts
const bytes = await call<ArrayBuffer>('read', path);
const png = await call<ArrayBuffer>('thumbnail', await file.arrayBuffer());
```

Large and binary calls take a faster path than small JSON ones, see [Wire format](reference/wire-format.md).

## Errors

Raise `Radbas::Desktop::ApiError` for expected failures. Its message reaches the page:

```crystal
app.handle("load", String) do |name|
  raise Radbas::Desktop::ApiError.new("no such note: #{name}") unless File.exists?(name)
  File.read(name)
end
```

```ts
try {
  await call('load', name);
}
catch (err) {
  // err is an ApiError, err.message is 'no such note: …'
}
```

Any other exception is logged and passed on with its message.

## Sync or async

`mode:` sets where a handler runs:

- **`:sync`** (default): on the UI thread, in the order the calls arrived. The UI is blocked while it runs, so keep
  it short. Anything that touches a window must be sync, including dialogs and `App#open_window`. Handlers never run
  inside the web view's message callback, so opening a modal dialog is fine.
- **`:async`**: on a worker thread (`Fiber::ExecutionContext::Parallel`), and the UI stays responsive. It must not
  touch a window. For side effects, use `publish`, and `focus`, `close` or `request_close` of a `Window`. All of
  those are thread safe.

The number of worker threads is `workers:` of `App.new` (default 4).

## The calling window

A second block parameter gets the `Radbas::Desktop::Call`. `call.window` is the window whose page called:

```crystal
app.handle("where", Nil) { |_, call| call.window.label }
```

That's how a handler opens a dialog in front of the right window, see [Files and dialogs](files-and-dialogs.md).

## Progress and cancelling

For long calls, `call.emit(data)` sends messages to the page's `onMessage` for this call. They arrive in order, and
before the result. `emit` is thread safe and ignored once the handler returned.

`call.cancelled?` is true once the page aborted the call through its `signal`. The page doesn't wait for an aborted
call, so the handler may stop early; whatever it returns is dropped.

```crystal
app.handle("import", String, mode: :async) do |path, call|
  lines = File.read_lines(path)
  lines.each_with_index do |line, i|
    break if call.cancelled?
    call.emit({done: i, total: lines.size})
    store(line)
  end
  lines.size
end
```

```ts
const importing = new AbortController();
cancelButton.onclick = () => importing.abort(); // rejects the call with an AbortError

const count = await call<number, { done: number; total: number }>('import', path, {
  onMessage: p => progress.value = p.done / p.total,
  signal: importing.signal,
});
```

## See also

- [Pushing data to the page](pushing-to-the-page.md): when Crystal starts the conversation
- [Crystal API](reference/crystal-api.md#radbasdesktopapp), [JS API](reference/js-api.md#calls)
