import {registerHooks} from 'node:module';
import type {ledgerUsageSnapshot} from '../../host-common/ledger-usage.mjs';

type ReadUsage = () => ReturnType<typeof ledgerUsageSnapshot>;

// The adopted Host currently emits physical_start_reserved. Until it
// publishes dispatch_cleanup_completed with usage, read the exact Ledger
// lent to RowRun through the original constructor. These assertions cover
// accounting and settlement. They leave public notification delivery untested.
export function observeInstalledRowRunLedgers(observe: (ledger: unknown, read: ReadUsage) => void) {
  const installed = import.meta.resolve('@actql/local-node/http-host');
  const paths = [
    new URL('../installed-row-run.mjs', import.meta.url).href,
    new URL('./adapters/host-node/installed-row-run.mjs', installed).href,
  ];
  const reader = new URL('./adapters/host-common/ledger-usage.mjs', installed).href;
  const key = import.meta.url;
  const symbol = Symbol.for(key);
  Object.assign(globalThis, {[symbol]: observe});
  const wrappers = new Map(paths.map(path => [path, 'data:text/javascript,' + encodeURIComponent(`
    import {startInstalledRowRun as start} from ${JSON.stringify(path)};
    import {ledgerUsageSnapshot} from ${JSON.stringify(reader)};
    export * from ${JSON.stringify(path)};
    export function startInstalledRowRun(options) {
      const owner = start(options);
      if (options.ledger !== undefined) {
        globalThis[Symbol.for(${JSON.stringify(key)})](
          options.ledger, () => ledgerUsageSnapshot(options.moon.clientProgramMultiCapturedLedgerUsage(options.ledger)));
      }
      return owner;
    }
  `)]));
  const hook = registerHooks({resolve(specifier, context, next) {
    const resolved = next(specifier, context);
    const wrapper = wrappers.get(resolved.url);
    return wrapper !== undefined && context.parentURL !== wrapper
      ? {...resolved, url: wrapper, shortCircuit: true} : resolved;
  }});
  return () => {
    hook.deregister();
    Reflect.deleteProperty(globalThis, symbol);
  };
}
