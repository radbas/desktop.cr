# radbas Desktop docs

## Start here

- [Getting started](getting-started.md): from the template to a running app and a release build

## Guides

How to do one thing, with an example.

- [Calling Crystal from the page](calling-crystal.md): handlers, payload types, bytes, errors, sync / async,
  progress and cancelling
- [Pushing data to the page](pushing-to-the-page.md): topics, `publish`, background work
- [Multiple windows](multiple-windows.md): labels, opening, owners, window events
- [Closing and quitting](closing-and-quitting.md): asking about unsaved changes, quit, crashes
- [Custom title bar](custom-title-bar.md): frameless windows, dragging, resizing, the background color
- [Page defaults](page-defaults.md): `installDefaults`, links, Content-Security-Policy
- [Dev workflow](dev-workflow.md): dev server, hot reload, debug builds
- [Files and dialogs](files-and-dialogs.md): native file dialogs, reading and writing files
- [Plugins](plugins.md): using the shipped plugins, writing your own
- [Building and shipping](building-and-shipping.md): release builds, icons, per-platform setup
- [Logs and debugging](logs-and-debugging.md): the app log, dev tools, state files
- [Updating](updating.md): moving to a new radbas Desktop version

## Reference

Everything, listed.

- [Crystal API](reference/crystal-api.md): `App`, `Window`, `Call`, `ApiError`, `Plugin`, `Dialog`, `Shell`, the env file
- [JS API](reference/js-api.md): every export of `@radbas/desktop` and its entry points
- [Built-in handlers](reference/built-in-handlers.md): `window`, `window/*`, `app/quit`, `log`, `dialog/*`, `shell/*`
- [Platforms](reference/platforms.md): requirements, origins, state folders, platform differences
- [Wire format](reference/wire-format.md): how the page and Crystal talk

## Working on radbas Desktop

- [Contributing](contributing.md): setup, checks, smoke tests, docs, releasing
- [DESIGN.md](../DESIGN.md): how the shard is built, and why
