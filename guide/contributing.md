# Contributing

How to work on radbas Desktop itself: the shard, the npm package and the template.

## Layout

| Path        | What                                                                                                      |
| ----------- | --------------------------------------------------------------------------------------------------------- |
| `src/`      | the `radbas-desktop` shard, see [DESIGN.md](../DESIGN.md#layout) for its layers                           |
| `js/`       | the `@radbas/desktop` npm package                                                                         |
| `template/` | the starter app, and the test app                                                                         |
| `spec/`     | shard specs; `spec/manual/` has smoke tests that need a display                                           |
| `bin/`      | the build script that apps get (`radbas-desktop`, `radbas-desktop.bat`) and `cross-check`                 |
| `guide/`    | these docs                                                                                                |

`template/` is also the test app. Its shard depends on the repo through `path: ..`, and its page is in the pnpm
workspace at the root together with `js/` (`"@radbas/desktop": "workspace:^"`). So changes to `src/` or `js/` show up
there without publishing anything.

Inside the repo, `@radbas/desktop` resolves to `js/src/*.ts` directly. A published package uses `js/dist/`
(`publishConfig` in `js/package.json`, built by `prepack`).

## Setup

```sh
pnpm install                # root: js/ and template/view/
shards install              # root: ameba for the specs and linting
```

## Checks

```sh
crystal spec                # shard specs
bin/cross-check             # type-checks the macOS and Windows code too (no Mac or Windows needed)
shards build ameba && bin/ameba
pnpm typecheck && pnpm lint # both packages
pnpm test                   # js/: the Vite plugin and the bridge script (js/inject/bridge.js)
```

`bin/cross-check` type-checks the specs, `spec/manual/` and the template for Linux, macOS (arm64, x86_64) and Windows
without linking. It catches compile errors in the other platforms' code, but only in code that is called. The app
still has to run on each platform.

CI ([.github/workflows/ci.yml](../.github/workflows/ci.yml)) runs these on every push to `main`, on pull requests and
weekly, with the latest Crystal and nightly, plus `crystal spec` on macOS and Windows. Releases have their own
workflow, see [Releasing](#releasing).

## Smoke tests

These need a display:

```sh
crystal run spec/manual/bridge_smoke.cr   # the bridge in a real window
crystal run spec/manual/windows_smoke.cr  # opening, closing and talking between windows
crystal run spec/manual/leak_smoke.cr     # what a window holds on to after its calls and close
crystal run spec/manual/bridge_bench.cr   # bridge throughput
```

## Running the template

```sh
cd template
shards install
(cd view && pnpm build)
crystal run src/main.cr     # debug build: dev tools (F12, right click → Inspect), debug log
bin/radbas-desktop build       # release build
```

`crystal run` embeds `view/dist` too, so rebuild the page (`pnpm build` in `template/view/`) after changing it, or
use the dev server (see [Dev workflow](dev-workflow.md)).

## Design

[DESIGN.md](../DESIGN.md) describes how the shard is laid out (the layers, the three web views, the platform code)
and why things are the way they are. Read it before changing `src/`, and add to it when a decision changes.

## Docs

- Guides (`guide/*.md`) show how to do one task, with a worked example, and link to the reference for complete
  lists.
- The reference (`guide/reference/`) lists everything, tersely, without narrative.
- Each fact lives in one place. When an API changes, update its reference page and every guide that uses it.

## Releasing

The shard and `@radbas/desktop` share one version (`crystal spec` checks that they match):

1. `pnpm release` asks for the new version (or pass it: `pnpm release patch|minor|major`). It bumps `shard.yml`,
   `js/package.json` and the version pins in [Getting started](getting-started.md), commits
   `chore: release vX.Y.Z` and tags `vX.Y.Z`, without pushing ([bump.config.ts](../bump.config.ts)).
2. Check the commit with `git show`, then `git push --follow-tags`.
3. The tag runs [.github/workflows/release.yml](../.github/workflows/release.yml): it checks that the tag matches
   both versions, publishes `@radbas/desktop` to npm and creates the GitHub Release, with notes generated from the
   commit messages.

npm publishes through trusted publishing, so no token is stored in the repository. Set it up once on npmjs.com,
under the package's settings: GitHub Actions, repository `radbas/desktop.cr`, workflow `release.yml`. A version
that is already on npm is skipped.
