import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeUnboxedReferenceOption} from '../../../host-common/compiler-binding.generated.mjs';
import {effectLedgerImplementationBounds} from '../../../host-node/effect-ledger-implementation-bounds.mjs';
import {httpsCredentialAuthorizationPrefix, httpsCredentialResponseHeaderByteLimit,
  httpsCredentialResponseReadQuantum} from '../../../site-node/https-credential-resource.mjs';
import {composeInstalledTargetMutationRecipe, measureInstalledEffectRecoveryInput}
  from '../../../host-node/installed-effect-plan.mjs';
import type {installedRowEffectConstructionLimits} from '../../../host-node/installed-row-effect.mjs';
import {gcsDeleteOperation, gcsTargetOperation} from './gcs-delete-driver.mjs';

export const gcsDeleteBounds = Object.freeze({
  metadata: Object.freeze({maxBytes: 8192, maxNodes: 1000, maxDepth: 12, maxEntries: 16}),
  maxTargetBytes: 4096, maxRequestBytes: 4096, maxResponseBytes: 8192,
  maxProjectionBytes: 8192, maxIdentityBytes: 16384, maxRecoveryBytes: 1024 * 1024,
});
type Capacity = object;
type Provider = Readonly<{
  gcsDeleteConstructionCapacity(phase: string, bytes: number, nodes: number, depth: number,
    entries: number, path: number, projection: number): unknown;
}>;
type Runtime = Readonly<{
  clientProgramInstalledTargetOnlyRecipeCapacities(request: Capacity, target: Capacity, reply: Capacity,
    cold: Capacity, limits: readonly number[], identityUnits: bigint, hostInputBytes: number): unknown;
  clientProgramInstalledEffectOperationExtentFromCapacityPrepare(operation: string, capacity: Capacity,
    transfer: bigint, physical: boolean): unknown;
  clientProgramInstalledEffectOperationStagedExtentPrepare(initial: unknown, maximum: unknown): unknown;
  clientProgramInstalledEffectHostInputCaptureRecipeExtentPrepare(operation: string, capacities: readonly Capacity[],
    bytes: number, nodes: number, depth: number): unknown;
  clientProgramInstalledSourceConstructionCapacity(retainedNodes: bigint, retainedText: bigint, retainedWire: bigint,
    workingNodes: bigint, workingText: bigint, workingWire: bigint): unknown;
  clientProgramComposeInstalledSourceConstructionCapacity(capacity: Capacity, components: readonly Capacity[]): unknown;
}>;
const fail = (): never => {throw Object.assign(new Error('InstalledGcsDeleteRecipeUnavailable'),
  {code: 'InstalledGcsDeleteRecipeUnavailable'});};

export function gcsDeleteRecipe({moon, providerMoon, limits, maxSecretBytes, identityUnits}: Readonly<{
  moon: Runtime; providerMoon: Provider; limits: ReturnType<typeof installedRowEffectConstructionLimits>;
  maxSecretBytes: number; identityUnits: bigint;
}>) {
  const {metadata, maxTargetBytes, maxRequestBytes, maxResponseBytes, maxProjectionBytes, maxRecoveryBytes} = gcsDeleteBounds;
  const {preview, body} = limits;
  const quote = (phase: string, bytes: number) => {
    const capacity = runtimeUnboxedReferenceOption(providerMoon.gcsDeleteConstructionCapacity(phase,
      bytes, metadata.maxNodes, metadata.maxDepth, metadata.maxEntries, maxTargetBytes, maxProjectionBytes));
    if (typeof capacity !== 'object' || capacity === null) return fail();
    return capacity;
  };
  const requestCapacity = quote('request', 0);
  const reply = quote('reply', 0);
  // The response parser and return stay on the original target child.
  // The HTTP envelope (encoded path, request/header pairs, and their copies)
  // stays there at the same time. These are construction clamps, not I/O limits.
  const path = BigInt(maxTargetBytes);
  const envelope = checked(moon.clientProgramInstalledSourceConstructionCapacity(
    40n, 4n * path + 256n, 0n, 96n, 12n * path + 1024n, 2n * path + 256n)) as Capacity;
  const parameters = [Math.max(preview.maxWireBytes, maxRecoveryBytes), preview.maxNodes, preview.maxDepth,
    body.maxBytes, body.maxNodes, body.maxDepth, maxRequestBytes, maxResponseBytes, maxRequestBytes, metadata.maxBytes,
    maxSecretBytes, httpsCredentialAuthorizationPrefix.length, httpsCredentialResponseHeaderByteLimit,
    Math.max(effectLedgerImplementationBounds.maxEntryBytes, effectLedgerImplementationBounds.maxResponseBytes),
    Math.max(effectLedgerImplementationBounds.maxNodes, effectLedgerImplementationBounds.maxOutcomeNodes),
    Math.max(effectLedgerImplementationBounds.maxDepth, effectLedgerImplementationBounds.maxOutcomeDepth),
    httpsCredentialResponseReadQuantum];
  const quantities = (targetBytes: number, hostBytes: number, recoveryBytes = hostBytes) => {
    const cold = quote('restore', recoveryBytes < 0 ? metadata.maxBytes : Math.min(metadata.maxBytes, recoveryBytes));
    const capacities = checked(moon.clientProgramInstalledTargetOnlyRecipeCapacities(
      requestCapacity, quote('target', targetBytes), reply, cold, parameters, identityUnits, hostBytes));
    if (!Array.isArray(capacities) || capacities.length !== 8) return fail();
    return capacities as Capacity[];
  };
  const initial = quantities(0, 0), maximum = quantities(metadata.maxBytes, -1);
  const captureExtent = (capacities: readonly Capacity[]) => checked(
    moon.clientProgramInstalledEffectHostInputCaptureRecipeExtentPrepare(gcsDeleteOperation,
      capacities.slice(0, 6), parameters[0], preview.maxNodes, preview.maxDepth));
  const extent = (operation: string, capacity: Capacity, transfer = 0n, physical = false) => checked(
    moon.clientProgramInstalledEffectOperationExtentFromCapacityPrepare(operation, capacity, transfer, physical));
  const stage = (first: unknown, last: unknown) =>
    checked(moon.clientProgramInstalledEffectOperationStagedExtentPrepare(first, last));
  const withEnvelope = (capacity: Capacity) => checked(
    moon.clientProgramComposeInstalledSourceConstructionCapacity(capacity, [envelope])) as Capacity;
  const warmExtent = captureExtent(initial);
  const largestExtent = captureExtent(maximum);
  return composeInstalledTargetMutationRecipe(moon, {
    capture: {operation: gcsDeleteOperation, extent: stage(warmExtent, largestExtent)},
    request: {operation: gcsDeleteOperation, extent: extent(gcsDeleteOperation, initial[2])},
    finalization: {operation: gcsDeleteOperation, extent: extent(gcsDeleteOperation, requestCapacity)},
    targets: [{operation: gcsTargetOperation, slot: 'target', maxTargetBytes,
      maxRequestBytes, maxResponseBytes: metadata.maxBytes,
      prepare(transfer) {
        const of = (values: Capacity[]) => extent(gcsTargetOperation, withEnvelope(values[6]), transfer, true);
        return {extent: stage(of(initial), of(maximum)), responseExtent(bytes, data) {
          if (!Number.isSafeInteger(bytes) || bytes < 0 || bytes > metadata.maxBytes ||
              data.byteLength !== bytes) return fail();
          return of(quantities(bytes, 0));
        }};
      }}],
    writes: () => [{operation: gcsDeleteOperation, maxTargetBytes, maxRequestBytes, maxResponseBytes,
      prepare: transfer => ({extent: extent(gcsDeleteOperation, withEnvelope(initial[3]), transfer, true)})}],
    recoveryInputExtent(previewWire, recovery, memberIndex) {
      const {previewBytes, recoveryBytes} = measureInstalledEffectRecoveryInput(previewWire, recovery,
        memberIndex, preview.maxWireBytes, maxRecoveryBytes, fail);
      return captureExtent(quantities(0, Math.max(previewBytes, recoveryBytes), recoveryBytes));
    },
    controlsPerRow: initial[4],
  });
}
