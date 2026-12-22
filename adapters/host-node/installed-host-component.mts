import {createHash, randomBytes} from 'node:crypto';
import {registerHooks} from 'node:module';
import packageCustody from './initial-control-package-custody.cjs';

// Observe the source on the actual loader's return, so an import from cache
// or a separate path read cannot manufacture evidence for the running Host.
export async function loadInstalledHostComponent<Runtime>() {
  const original = packageCustody.ordinaryInstalledHostComponent();
  if (original !== undefined) {
    return {module: original.module as Runtime, componentCid: original.componentCid, assertCurrent: original.assertCurrent};
  }
  const entry = new URL('../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
    import.meta.url);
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

type InstantiableHost = Readonly<{instantiate(inputs: {hashSeed: number}): unknown}>;
let installedHostModule: ReturnType<typeof loadInstalledHostComponent<InstantiableHost>> | undefined;

// Every original gets the same staged component and its own physical seed.
export async function instantiateInstalledNodeHost<Host>() {
  const {module, componentCid, assertCurrent} = await (installedHostModule ??= loadInstalledHostComponent<InstantiableHost>());
  assertCurrent?.();
  return {host: module.instantiate({hashSeed: randomBytes(4).readInt32LE()}) as Host, componentCid};
}
