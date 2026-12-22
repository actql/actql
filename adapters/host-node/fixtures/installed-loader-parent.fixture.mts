import {realpathSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import * as sourceServices from '../installed-host-services.mjs';
import {createInstalledLoaderParent as createParent} from './installed-loader-parent-with-ports.fixture.mjs';

type Parent = Parameters<typeof createParent>[0];
type Ports = Pick<Parent, 'preparation' | 'servicePorts'>;

// A retained normal runtime has its own physical Resource module instance.
// Equal source-side bytes cannot open that runtime's original parent ports.
const preparationUrl = process.env.ACTQL_TEST_BOUND_CONSTRUCTION_RUNTIME === undefined
  ? new URL('../../local-node/request-preparation-adapter.mjs', import.meta.url)
  : new URL('../../../../../adapters/local-node/request-preparation-adapter.mjs',
    pathToFileURL(realpathSync(process.env.ACTQL_TEST_BOUND_CONSTRUCTION_RUNTIME)));
const defaultPreparation: Ports['preparation'] = await import(preparationUrl.href);

export function createInstalledLoaderParent(input: Omit<Parent, keyof Ports> & Partial<Ports>) {
  return createParent({...input,
    preparation: input.preparation ?? defaultPreparation,
    servicePorts: input.servicePorts ?? sourceServices,
  });
}

type FailureData = Readonly<{code?: unknown; primaryFailure?: unknown; cause?: unknown}>;

// A common failure wrapper must preserve, not replace, the specific original
// refusal. Inspect only error identities/codes, never retained input or secrets.
export function installedFailureCode(code: string) {
  return (failure: unknown) => {
    const pending = [failure], seen = new Set<object>();
    while (pending.length && seen.size < 12) {
      const value = pending.shift();
      if (!value || typeof value !== 'object' || seen.has(value)) continue;
      seen.add(value);
      if ((value as FailureData).code === code) return true;
      pending.push((value as FailureData).primaryFailure, (value as FailureData).cause);
    }
    return false;
  };
}
