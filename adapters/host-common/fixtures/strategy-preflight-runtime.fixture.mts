import type {StrategyPreflightReject} from '../runtime-execution-control.mjs';

export async function loadStrategyPreflightRuntime(): Promise<StrategyPreflightReject> {
  const {clientRejectStrategyPreflight} = await import(new URL(
    '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url,
  ).href);
  return clientRejectStrategyPreflight;
}
