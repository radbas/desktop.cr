# Files and dialogs

The page has no file access of its own. It can let the user pick paths with the native file dialogs, and it reads and
writes files through the app's own handlers. This guide shows both halves.

## Register the dialog plugin

```crystal
require "radbas-desktop"
require "radbas-desktop/plugins/dialog"

app.use(Radbas::Desktop::Dialog::Handler.new)
```

## Pick a file in the page

```ts
import { dialog } from '@radbas/desktop/dialog';

const files = await dialog.open({ multiple: true, filters: [{ name: 'Images', extensions: ['png', 'jpg'] }] });
const target = await dialog.save({ defaultPath: '~/Documents/report.pdf' }); // null when cancelled
```

`open` returns absolute paths and `save` returns one path. Both return null when cancelled. `save` asks before
overwriting. `directory: true` picks folders instead of files. All options are in
[Built-in handlers](reference/built-in-handlers.md#dialogopen-dialogsave).

The dialogs are modal to the window that called. Only one can be open in the whole app; a second one rejects with an
`ApiError`.

## Read and write the file

The page only gets the path. Reading or writing the file is up to the app's own handlers:

```crystal
record WriteRequest, path : String, text : String do
  include JSON::Serializable
end

app.handle("fs/read", String, mode: :async) { |path| File.read(path) }
app.handle("fs/write", WriteRequest, mode: :async) do |request|
  File.write(request.path, request.text)
  nil
end
```

```ts
const [path] = (await dialog.open()) ?? [];
if (path) {
  editor.value = await call<string>('fs/read', path);
}
```

Return `Bytes` for binary files: the page gets an `ArrayBuffer`, without base64 (see
[Calling Crystal](calling-crystal.md#binary-data)). The template's `src/main.cr` has a small set of `fs/*` handlers.

Every path the page sends can be any path the user's account can reach. Check it in the handler if that matters for
your app.

## Dialogs from Crystal

The same dialogs are `Radbas::Desktop::Dialog.open(window, ...)` and `.save(window, ...)`, with the options as keyword
arguments. Call them from a sync handler, so they run on the UI thread. They work without the handler being
registered; a second dialog raises `Dialog::AlreadyOpen`.

```crystal
app.handle("import", Nil) do |_, call|
  csv = Radbas::Desktop::Dialog::FileFilter.new("CSV", ["csv"])
  paths = Radbas::Desktop::Dialog.open(call.window, title: "Import", filters: [csv]) # modal to the window that called
  paths.try { |chosen| File.read_lines(chosen.first).size }
end
```

## `<input type="file">`

It works too, but it only gives the page the file contents, not the path.

## Platform differences

On macOS there is no filter menu: the extensions of all filters are allowed. See
[Platforms: file dialogs](reference/platforms.md#file-dialogs).

## See also

- [Plugins](plugins.md)
- [Crystal API: `Dialog`](reference/crystal-api.md#radbasdesktopdialog-plugin)
