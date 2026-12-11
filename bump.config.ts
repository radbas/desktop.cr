import { defineConfig } from 'bumpp';

// `pnpm release`: bumps the shard and @radbas/desktop together, commits and tags. Push with
// `git push --follow-tags`, the tag runs .github/workflows/release.yml.
export default defineConfig({
  // js/package.json first: bumpp reads the current version from the first JSON file
  files: ['js/package.json', 'shard.yml', 'guide/getting-started.md'],
  commit: 'chore: release v%s',
  tag: 'v%s',
  push: false,
});
