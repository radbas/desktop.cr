# Updating

How to move an app to a new version of radbas View.

The `radbas-view` shard and the `@radbas/view` npm package always share the same version. Update both together:

1. In `shard.yml`, bump the `radbas-view` version, then run `shards update radbas-view`. This also updates
   `bin/radbas-view`.
2. In `view/package.json`, bump `@radbas/view` to the same version, then run `pnpm install` in `view/`.
3. Rebuild the page and the app.
4. Commit `shard.lock` and `view/pnpm-lock.yaml`.

If the versions differ, `@radbas/view` warns in the console and the app log.

## See also

- [Getting started](getting-started.md#2-point-it-at-the-released-framework)
