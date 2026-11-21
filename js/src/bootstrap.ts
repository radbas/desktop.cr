import './globals.ts';

type LoadedFile = { data: string; type: string };
type LoadError = { error: true; message: string };

/**
 * Loads style.css and app.js from the Crystal side (`fs/load_file`).
 *
 * Inlined into the built index.html via `toString()` (see vite.ts),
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

    // inline, allowed by its hash in the CSP
    const script = document.createElement('script');
    script.type = 'module';
    script.textContent = app.data;
    document.head.appendChild(script);
  }
  catch (err) {
    console.error(err);
    __call('log', { level: 'error', message: `bootstrap: ${err}` }).catch(() => {});
    document.body.textContent = `failed to load: ${err instanceof Error ? err.message : String(err)}`;
  }
}
