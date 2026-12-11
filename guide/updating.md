# Updating

How to move an app to a new version of radbas Desktop.

The `radbas-desktop` shard and the `@radbas/desktop` npm package always share the same version. Update both together:

1. In `shard.yml`, bump the `radbas-desktop` version, then run `shards update radbas-desktop`. This also updates
   `bin/radbas-desktop`.
2. In `view/package.json`, bump `@radbas/desktop` to the same version, then run `pnpm install` in `view/`.
3. Rebuild the page and the app.
4. Commit `shard.lock` and `view/pnpm-lock.yaml`.

If the versions differ, `@radbas/desktop` warns in the console and the app log.

## See also

- [Getting started](getting-started.md#2-point-it-at-the-released-framework)
