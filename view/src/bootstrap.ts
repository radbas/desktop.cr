type LoadedFile = { data: string; type: string };
type LoadError = { error: true; message: string };

/**
 * Loads style.css and app.js from the Crystal side (`fs/load_file`).
 *
 * Inlined into the built index.html via `toString()` (see vite.config.ts),
 * so it must not use imports or anything outside its own body.
 */
export async function bootstrap() {
  const load = async (name: string): Promise<LoadedFile> => {
    const file = await __call('fs/load_file', name) as LoadedFile | LoadError;
    if ('error' in file) {
      throw new Error(file.message);
    }
    return file;
  };

  try {
    const [style, app] = await Promise.all([load('style.css'), load('app.js')]);

    const el = document.createElement('style');
    el.textContent = style.data;
    document.head.appendChild(el);

    const url = URL.createObjectURL(new Blob([app.data], { type: app.type }));
    try {
      await import(/* @vite-ignore */ url);
    }
    finally {
      URL.revokeObjectURL(url);
    }
  }
  catch (err) {
    console.error(err);
    document.body.textContent = `failed to load: ${err instanceof Error ? err.message : String(err)}`;
  }
}
