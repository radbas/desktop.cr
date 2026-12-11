# Plugins

A plugin is a feature the app opts into. It has three parts:

- a Crystal API that works without a page
- a handler that makes it callable from the page
- a typed wrapper for the page

This guide covers using the shipped plugins and writing your own.

## Use a plugin

The shard ships `dialog` and `shell`. Nothing of a plugin is compiled in, or callable from the page, until the app
requires and uses it:

```crystal
require "radbas-desktop"
require "radbas-desktop/plugins/dialog"
require "radbas-desktop/plugins/shell"

app.use(Radbas::Desktop::Dialog::Handler.new) # dialog.open() / .save() from '@radbas/desktop/dialog'
app.use(Radbas::Desktop::Shell::Handler.new)  # openUrl() from '@radbas/desktop/shell'
```

| Plugin   | Crystal                                     | Page                               | Guide                                       |
| -------- | ------------------------------------------- | ---------------------------------- | ------------------------------------------- |
| `dialog` | `Radbas::Desktop::Dialog.open`, `.save`     | `dialog.open()`, `dialog.save()`   | [Files and dialogs](files-and-dialogs.md)   |
| `shell`  | `Radbas::Desktop::Shell.open_url`           | `openUrl()`                        | [Page defaults](page-defaults.md#links)     |

## Write a plugin

An app's own plugins work the same way, and the shipped ones use nothing an app can't. A plugin includes
`Radbas::Desktop::Plugin` and registers its handlers with `app.handle` in `register(app)`. `app.use` calls it once.

Name its handlers `<plugin>/<action>`. A name that is taken raises `ArgumentError`, so a plugin can't be used twice
either.

```crystal
class Clipboard
  include Radbas::Desktop::Plugin

  def register(app : Radbas::Desktop::App) : Nil
    app.handle("clipboard/read_text", Nil) { |_, call| Clipboard.read_text(call.window) }
    app.handle("clipboard/write_text", String) { |text, call| Clipboard.write_text(call.window, text) }
  end

  # the Crystal API, usable without the page
  def self.read_text(window : Radbas::Desktop::Window) : String?
    # ... platform code, picked with {% if flag?(:windows) %} ... {% end %}
  end

  def self.write_text(window : Radbas::Desktop::Window, text : String) : Nil
    # ...
  end
end

app.use(Clipboard.new)
```

## Platform code

Platform code gets the native window from `window.native_handle`:

| Platform | Handle       |
| -------- | ------------ |
| Linux    | `GtkWindow*` |
| macOS    | `NSWindow*`  |
| Windows  | `HWND`       |

Use it only on the UI thread (a sync handler). It raises once the window has closed.

The shipped plugins are worked examples: one file per platform under `src/radbas-desktop/plugins/<name>/`, plus a
`handler.cr`. To check that the other platforms' code compiles without their machines, see `bin/cross-check` in
[Contributing](contributing.md).

## The page side

The page side is a wrapper around `call()`:

```ts
import { call } from '@radbas/desktop';

export const clipboard = {
  readText: () => call<string | null>('clipboard/read_text'),
  writeText: (text: string) => call<null>('clipboard/write_text', text),
};
```

## See also

- [Calling Crystal](calling-crystal.md): handler types and modes
- [DESIGN.md: Plugins](../DESIGN.md#plugins)
