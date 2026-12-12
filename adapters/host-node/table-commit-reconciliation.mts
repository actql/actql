// Readonly original-operation recovery under the existing Effect evidence,
// Ledger and typed Table outcome owners. This path never claims or sends a write.
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {readAuthorizedEffectResponse} from './effect-response-recovery.mjs';
import {snapshotEffectDispatchClaim} from './effect-physical-dispatch.mjs';
import {projectOriginalTableCommitResponse, settleSavedTableCommit} from './table-commit-outcome.mjs';

import type {effectApplicationControl} from '../host-common/effect-application-control.mjs';
import type {captureClaimedEffectResponse, EffectDispatchClaim} from './effect-physical-dispatch.mjs';

type EffectControl = Pick<ReturnType<typeof effectApplicationControl>, 'admitMemberRow' | 'previewMemberKind' |
  'logicalItemLocatorCid' | 'admitLedgerEntry' | 'ledgerEntryMatchesBasis' |
  'ledgerEntryStateCode' | 'ledgerEntryAdmitsDispatch'>;
type Receipt = ReturnType<ReturnType<typeof effectApplicationControl>['admitRowOutcomeReceiptFromResponse']>;
type Settlement = Parameters<typeof settleSavedTableCommit<EffectDispatchClaim, Receipt>>[0];
type StoredResponse = NonNullable<ReturnType<Settlement['ledger']['readClaimedResponse']>>;
type EvidenceOptions = Parameters<typeof readAuthorizedEffectResponse<StoredResponse>>[0];
type ReconciliationControl = Omit<Settlement['control'], 'tablePreviewLedgerBinding'> & Readonly<{
  tablePreviewLedgerBinding(preview: object): ReturnType<Settlement['control']['tablePreviewLedgerBinding']> &
    Readonly<{rowPreviewCid: string}>;
}>;
type Bridge = Settlement['bridge'] & Readonly<{
  reconcileOperation(operation: unknown, signal?: AbortSignal): Promise<unknown>;
}>;
type Ledger = Settlement['ledger'] & EvidenceOptions['ledger'] &
  Pick<Parameters<typeof captureClaimedEffectResponse>[0]['ledger'], 'recordResponse'> &
  Readonly<{history(locatorCid: string, maxRevisions: number): readonly Readonly<{entryJson: string}>[]}>;
type ReconciliationOptions = Omit<Settlement, 'control' | 'ledger' | 'bridge'> & Readonly<{
  control: ReconciliationControl; ledger: Ledger; bridge: Bridge; commonMoon: unknown;
  authorizeEvidenceRead: EvidenceOptions['authorizeEvidenceRead']; credentialUseCid: string;
  maxRevisions: number; entryLimits: Settlement['limits']; signal?: AbortSignal;
}>;
type Operation = Readonly<{request_cid: string; catalog_identity_cid: string}>;
type LookupReply = Readonly<{ok?: unknown; result?: unknown}>;

const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const cid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value);
type UnknownOutcome = Extract<ReturnType<typeof settleSavedTableCommit>, {status: 'unknown'}>;
const unknown = (): UnknownOutcome => Object.freeze({status: 'unknown'});

export async function observeOriginalTableOperation(
  operation: Operation, bridge: Bridge, limits: Settlement['limits'], signal?: AbortSignal,
) {
  const result = await bridge.reconcileOperation(operation, signal);
  signal?.throwIfAborted();
  const responseBytes = Buffer.from(JSON.stringify(result));
  if (responseBytes.byteLength > limits.maxWireBytes) fail('TableCommitResponseLimit');
  const observed = JSON.parse(responseBytes.toString('utf8')) as LookupReply | null;
  if (typeof observed?.ok !== 'boolean' || observed.result === null ||
      observed.result === undefined) return undefined;
  return {statusCode: observed.ok ? 200 : 409, responseBytes};
}

export async function reconcileOriginalTableCommit({control, commonMoon, ledger,
  tablePreview, claim, bridge, authorizeEvidenceRead, credentialUseCid,
  maxRevisions, entryLimits, limits, signal}: ReconciliationOptions) {
  if (typeof bridge?.reconcileOperation !== 'function' || !cid(credentialUseCid) ||
      !Number.isSafeInteger(maxRevisions) || maxRevisions < 1 ||
      !(['maxWireBytes', 'maxNodes', 'maxDepth'] as const).every(key =>
        Number.isSafeInteger(limits?.[key]) && limits[key] > 0 &&
        Number.isSafeInteger(entryLimits?.[key]) && entryLimits[key] > 0)) {
    fail('InvalidTableCommitReconciliation');
  }
  const ownedClaim = snapshotEffectDispatchClaim(claim);
  const binding = control.tablePreviewLedgerBinding(tablePreview);
  const operation = JSON.parse(binding.operationWire) as Operation;
  if (ownedClaim.canonicalRequestCid !== operation.request_cid ||
      ownedClaim.intentFingerprintCid !== binding.rowPreviewCid) {
    fail('ForeignTableDispatchRequest');
  }
  const effect: EffectControl = runtimeCore(commonMoon).effectApplicationControl;
  effect.admitMemberRow(binding.preview, binding.memberIndex, 0,
    effect.previewMemberKind(binding.preview, binding.memberIndex)!,
    ownedClaim.scope, binding.rowPreviewCid, ownedClaim.locator, ownedClaim.key);
  const read = () => readAuthorizedEffectResponse({ledger, claims: ownedClaim,
    commonMoon, expectedRequestCid: operation.request_cid,
    providerBinding: {catalogIdentityCid: operation.catalog_identity_cid},
    authorizeEvidenceRead, invalidCode: 'InvalidTableCommitEvidenceRead',
    foreignCode: 'ForeignTableDispatchRequest'});
  const settle = () => settleSavedTableCommit({control, ledger, tablePreview, bridge,
    claim: ownedClaim, limits});
  signal?.throwIfAborted();
  const initial = await read();
  signal?.throwIfAborted();
  if (initial.stored !== undefined) return settle();

  // The validated complete history must contain the original possible dispatch.
  // Prepared/missing intent is not permission to query-and-manufacture a send.
  // The common Ledger verifies its chain; common admission verifies its basis.
  let dispatching: unknown;
  for (const row of ledger.history(effect.logicalItemLocatorCid(ownedClaim.locator),
    maxRevisions)) {
    const entry = effect.admitLedgerEntry(row.entryJson, entryLimits.maxWireBytes,
      entryLimits.maxNodes, entryLimits.maxDepth);
    if (!effect.ledgerEntryMatchesBasis(entry, ownedClaim.basis)) {
      fail('ForeignTableDispatchRequest');
    }
    if (effect.ledgerEntryStateCode(entry) !== 1) continue;
    if (dispatching !== undefined || !effect.ledgerEntryAdmitsDispatch(entry,
      ownedClaim.scope, ownedClaim.locator, ownedClaim.key,
      ownedClaim.canonicalRequestCid)) fail('ForeignTableDispatchRequest');
    dispatching = entry;
  }
  if (dispatching === undefined) return unknown();

  // Snapshot before the next authorization await. This is a Catalog lookup
  // observation, not an invented reconstruction of the lost transport reply.
  const observed = await observeOriginalTableOperation(operation, bridge, limits, signal);
  // Recheck current evidence access and consume a concurrent observer's saved
  // response rather than replacing its bytes, credential use or revision.
  const afterLookup = await read();
  signal?.throwIfAborted();
  if (afterLookup.stored !== undefined) return settle();
  if (observed === undefined) return unknown();
  const {statusCode, responseBytes} = observed;
  // Validate the original request, schema/mapping, expected UUID and immutable
  // row count before adding evidence. No current-head success inference.
  projectOriginalTableCommitResponse({control, tablePreview, bridge, limits}, {responseBytes, statusCode});
  try {
    ledger.recordResponse({dispatching, scope: ownedClaim.scope,
      locator: ownedClaim.locator, key: ownedClaim.key,
      canonicalRequestCid: operation.request_cid, credentialUseCid,
      statusCode, responseBytes});
  } catch (error) {
    // Another process can win the response CAS after our read. Its exact
    // durable bytes remain authoritative; an unrelated failure stays a failure.
    if ((error as {code?: unknown} | null | undefined)?.code !== 'EffectPhysicalResponseCollision' ||
        ledger.readClaimedResponse(ownedClaim) === undefined) throw error;
  }
  // Only the response durably owned by the original dispatch can issue the
  // existing outcome Receipt and terminal Ledger transition.
  return settle();
}
