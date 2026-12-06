import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {canonicalJson} from './local-account-config.mjs';
import {bindScopedNodeValuesJournal, type NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {WireControlOperationLookup, WireControlOperationRef} from '../../packages/client-wire/index.js';

type ScopedJournal = ReturnType<typeof bindScopedNodeValuesJournal>;
type ReadRows = Parameters<Parameters<ScopedJournal['read']>[0]>[0];
export type ControlHistoryLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type ConfiguredJournal = Readonly<{
  readControlHistoryRow(namespace: string, scope: string, run: string, operation: string,
    receiptBytes: number, receiptCid: string | null, definitionBytes: number): object | undefined;
  controlHistoryDefinitionLimit: number;
}>;
type Runtime = Readonly<{
  clientNodeLocalDebugEvidenceLimits(): unknown;
  clientNodeReadOrdinaryControlHistory(journal: ScopedJournal, read: (rows: ReadRows) => object): unknown;
  clientNodeReadConfiguredControlHistory(reference: object, read: ConfiguredJournal['readControlHistoryRow'],
    current: () => boolean, fundMetadata: (bytes: number) => void, fundConstruction: (bytes: bigint) => void,
    maxDefinitionBytes: number): unknown;
  clientNodeLookupControlOperation(operation: string, current: () => boolean,
    select: (reference: object) => unknown, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
}>;

export function bindNodeControlHistory(moon: unknown) {
  const runtime = moon as Runtime;
  const bounds = runtime.clientNodeLocalDebugEvidenceLimits();
  const evidenceLimits = Object.freeze({
    maxWireBytes: runtimeField(bounds, 0) as number,
    maxNodes: runtimeField(bounds, 1) as number,
    maxDepth: runtimeField(bounds, 2) as number,
  });
  function lookup(operation: WireControlOperationRef, limits: ControlHistoryLimits, current: () => boolean,
    select: (reference: object) => unknown) {
    const result = runtime.clientNodeLookupControlOperation(canonicalJson(operation), current, select,
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth);
    if (runtimeIsError(result)) {
      const code = runtimeField(result, 0) as string;
      throw Object.assign(new Error(code), {code});
    }
    return JSON.parse(checked(result) as string) as WireControlOperationLookup;
  }
  return Object.freeze({
    evidenceLimits,
    ordinary(journal: NodeValuesJournal, read: (rows: ReadRows) => object): SynchronousRuntimeData {
      const result = runtime.clientNodeReadOrdinaryControlHistory(bindScopedNodeValuesJournal(journal), read);
      if (runtimeIsError(result)) throw runtimeField(result, 0);
      return checked(result) as SynchronousRuntimeData;
    },
    configured(journal: ConfiguredJournal, operation: WireControlOperationRef, limits: ControlHistoryLimits,
      current: () => boolean, fundMetadata: (bytes: number) => void, fundConstruction: (bytes: number) => void) {
      return lookup(operation, limits, current, reference =>
        runtime.clientNodeReadConfiguredControlHistory(reference, journal.readControlHistoryRow, current,
          fundMetadata, bytes => fundConstruction(Number(bytes)), journal.controlHistoryDefinitionLimit));
    },
    lookup,
  });
}
