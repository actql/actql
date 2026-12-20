import {createHash} from 'node:crypto';
import {registerHooks} from 'node:module';

// Observe the source on the actual loader's return, so an import from cache
// or a separate path read cannot manufacture evidence for the running Host.
export async function loadInstalledHostComponent<Runtime>(entry: URL) {
  let componentCid: string | undefined;
  const hooks = registerHooks({
    load(url, context, next) {
      const loaded = next(url, context);
      const source = loaded.source;
      if (url === entry.href && loaded.format === 'module' && source != null) {
        const bytes = source instanceof ArrayBuffer ? new Uint8Array(source) : source;
        componentCid = 'sha256:' + createHash('sha256').update(bytes).digest('hex');
      }
      return loaded;
    },
  });
  try {
    const module: Runtime = await import(entry.href);
    return {module, componentCid};
  } finally {
    hooks.deregister();
  }
}
