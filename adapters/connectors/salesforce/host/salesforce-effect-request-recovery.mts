import {checked} from '../../../host-common/runtime-result.mjs';
import {recoverRetainedSalesforceCatalog} from
  '../site/salesforce-catalog-recovery.mjs';
import {recoverNamedSalesforceObservation} from
  '../site/salesforce-named-describe.mjs';

import type {ObservationBinding} from './installed-salesforce-site.mjs';

type NamedRecovery = Parameters<typeof recoverNamedSalesforceObservation>[0];
type CatalogRecovery = Parameters<typeof recoverRetainedSalesforceCatalog>[0];
type Resize = Parameters<NonNullable<NamedRecovery['beforeRecover']>>;
type RecoveryQuote = Readonly<{evidence: Resize[0]; bodies: Resize[1]}> | Readonly<{fallback: true}>;
type Runtime = Readonly<{
  salesforceAdmitRecoveryPreview(wire: string, run: string, context: string, bytes: number, nodes: number, depth: number): unknown;
  salesforceRecoveryPreviewMemberCount(preview: unknown): number;
  salesforceRecoveryPreviewRowCount(preview: unknown, member: number): number;
  salesforceRecoverSingleWriteRequest(preview: unknown, member: number, row: number, projection: unknown,
    apiVersion: string, bodyBytes: number, bodyNodes: number, bodyDepth: number, pathBytes: number, targetBytes: number,
    requestBytes: number, identityBytes: number, origin: string, canonicalRequestCid: string): unknown;
}>;
type WriteProjectionRuntime = Readonly<{
  salesforcePrepareWriteProjection(observation: unknown, namespace: string, principal: string,
    environment: string, revision: string, org: string, site: string, generation: number,
    registration: string, connectorRevision: string, origin: string, invocation: string,
    dispatch: string, occurrence: string, resource: string, operation: number,
    externalId: string, fields: readonly string[], maxFields: number): unknown;
}>;
type Claim = Readonly<{canonicalRequestCid?: string}>;
type PreparedMember = Readonly<{projection: unknown; apiVersion: string; resourceOrigin: string; claims: readonly Claim[]}>;
type RecoveryInputs = Readonly<{
  previewWire: string; runIdentityCid: string; authoringContextCid: string; maxMembers: number; maxRows: number;
  previewLimits: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
  bodyLimits: Readonly<{maxBytes: number; maxNodes: number; maxDepth: number}>;
  requestLimits: Readonly<{maxPathBytes: number; maxTargetBytes: number; maxBodyBytes: number}>;
  memberIndexes?: readonly number[];
}>;
type Prepared = RecoveryInputs & Readonly<{moon: Runtime; members: readonly PreparedMember[]; maxIdentityBytes?: number}>;
type CaptureEntry = Readonly<{memberIndex: number; kind: string; wire: string; observationCid: string}>;
type Captured = RecoveryInputs & Readonly<{
  moon: Runtime & NamedRecovery['moon'] & CatalogRecovery['moon'] & WriteProjectionRuntime;
  recovered: Readonly<{connectorRecovery: readonly CaptureEntry[]}>;
  recorded: Readonly<{members: readonly Pick<PreparedMember, 'claims'>[]}>;
  maxRetainedBytes: number; reserveRecoveryInput?: (memberIndex: number, quote: RecoveryQuote) => unknown;
}>;
type Preview = Readonly<{invocation_cid: string; effects: readonly Readonly<{effect_kind: string;
  write_footprint?: Readonly<{resource_kind: string}>}>[]}>;
type RequestBinding = Readonly<{dispatchKeyCid: string; canonicalRequestCid: string}>;
type CaptureProfile = Readonly<{
  operation: string; resourceName: string; apiVersion: string; resourceOrigin: string; externalTargetField: string;
  fieldNames: readonly string[]; evidence: NamedRecovery['evidence']; catalog: CatalogRecovery['retained'];
  requestBindings?: readonly RequestBinding[];
}>;
type RebuildRequest = Runtime['salesforceRecoverSingleWriteRequest'];
type SelectedRecoveryRuntime = Captured['moon'] & Readonly<{
  salesforceRecoverSelectedSingleWriteRequest(preview: unknown, member: number, row: number, source: number,
    projection: unknown, apiVersion: string, bodyBytes: number, bodyNodes: number, bodyDepth: number,
    pathBytes: number, targetBytes: number, requestBytes: number, identityBytes: number, origin: string,
    canonicalRequestCid: string): unknown;
}>;
type CheckedCatalog = Pick<Captured, 'bodyLimits' | 'requestLimits' | 'maxRows' | 'maxRetainedBytes'> & Readonly<{
  // Undefined quotes the existing named recovery prelude. The second
  // callback grows that reservation for the original decoded Describe bytes.
  reserveRecoveryInput(memberIndex: number, quote?: RecoveryQuote): boolean;
  moon: SelectedRecoveryRuntime;
  preview: unknown;
  invocationCid: string;
  resource: string;
  rows: readonly Readonly<{sourceIndex: number; dispatchKeyCid: string}>[];
  maxIdentityBytes: number;
  recovery: CaptureEntry;
}>;
const cidPattern = /^sha256:[a-f0-9]{64}$/u;

const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

// Select original positions in the unchanged whole Preview. Read the caller's
// length and each selected index once, before invoking any Catalog decoder.
function selectedMemberIndexes(value: readonly number[] | undefined, count: number, maximum: number, code: string) {
  if (!Number.isSafeInteger(maximum) || maximum < 1 ||
      !Number.isSafeInteger(count) || count < 1 || count > maximum) fail(code);
  if (value === undefined) return Array.from({length: count}, (_, index) => index);
  if (!Array.isArray(value)) fail(code);
  const length = value.length;
  if (!Number.isSafeInteger(length) || length < 1 || length > count) fail(code);
  const selected: number[] = [];
  let previous = -1;
  for (let index = 0; index < length; index++) {
    const memberIndex = value[index];
    if (!Number.isSafeInteger(memberIndex) || memberIndex <= previous ||
        memberIndex >= count) fail(code);
    selected.push(memberIndex);
    previous = memberIndex;
  }
  return Object.freeze(selected);
}

// Synchronous, bounded reconstruction only: the caller retains Run, cancellation,
// current authorization, response custody and physical send responsibilities.
// Rebuild provider request material from a recovered Preview and exact
// prepared Ledger claims. This does not restore apply or credential authority.
// The ordinary apply owner must repeat whole-set and current Site admission.
export function recoverPreparedSalesforceSingleRequests({
  moon, previewWire, runIdentityCid, authoringContextCid, members,
  previewLimits, bodyLimits, requestLimits, maxMembers, maxRows,
  maxIdentityBytes = 4096, memberIndexes,
}: Prepared) {
  const positive = (value: number) => Number.isSafeInteger(value) && value > 0;
  if (!moon || typeof previewWire !== 'string' ||
      typeof runIdentityCid !== 'string' ||
      typeof authoringContextCid !== 'string' ||
      !Array.isArray(members) || members.length === 0 ||
      !positive(maxMembers) || members.length > maxMembers ||
      !positive(maxRows) || maxRows > 100_000 ||
      !previewLimits || !bodyLimits || !requestLimits ||
      !positive(previewLimits.maxWireBytes) ||
      !positive(previewLimits.maxNodes) ||
      !positive(previewLimits.maxDepth) ||
      !positive(bodyLimits.maxBytes) ||
      !positive(bodyLimits.maxNodes) ||
      !positive(bodyLimits.maxDepth) ||
      !positive(requestLimits.maxPathBytes) ||
      !positive(requestLimits.maxTargetBytes) ||
      !positive(requestLimits.maxBodyBytes) ||
      !positive(maxIdentityBytes)) {
    fail('InvalidSalesforcePreparedRequestRecovery');
  }
  let totalRows = 0;
  for (const member of members) {
    if (!member?.projection || typeof member.apiVersion !== 'string' ||
        typeof member.resourceOrigin !== 'string' ||
        !Array.isArray(member.claims) || member.claims.length === 0) {
      fail('InvalidSalesforcePreparedRequestRecovery');
    }
    totalRows += member.claims.length;
    if (totalRows > maxRows) fail('InvalidSalesforcePreparedRequestRecovery');
  }
  const preview = checked(moon.salesforceAdmitRecoveryPreview(
    previewWire, runIdentityCid, authoringContextCid,
    previewLimits.maxWireBytes, previewLimits.maxNodes,
    previewLimits.maxDepth));
  return rebuildPreparedRequests({moon, preview, members, maxMembers, memberIndexes,
    bodyLimits, requestLimits, maxIdentityBytes});
}

function rebuildPreparedRequests({moon, preview, members, maxMembers, memberIndexes,
  bodyLimits, requestLimits, maxIdentityBytes}: Pick<Prepared, 'moon' | 'members' |
    'maxMembers' | 'memberIndexes' | 'bodyLimits' | 'requestLimits'> & Readonly<{preview: unknown; maxIdentityBytes: number}>,
  rebuild: RebuildRequest = (...args) => moon.salesforceRecoverSingleWriteRequest(...args)) {
  const selected = selectedMemberIndexes(memberIndexes,
    moon.salesforceRecoveryPreviewMemberCount(preview), maxMembers,
    'InvalidSalesforcePreparedRequestRecovery');
  if (selected.length !== members.length) {
    fail('InvalidSalesforcePreparedRequestRecovery');
  }
  const requests = members.map((member: PreparedMember, selectedIndex) => {
    const memberIndex = selected[selectedIndex];
    if (moon.salesforceRecoveryPreviewRowCount(preview, memberIndex) !==
        member.claims.length) {
      fail('InvalidSalesforcePreparedRequestRecovery');
    }
    return Object.freeze(member.claims.map((claim, rowIndex) => {
      if (typeof claim?.canonicalRequestCid !== 'string') {
        fail('InvalidSalesforcePreparedRequestRecovery');
      }
      return checked(rebuild(
        preview, memberIndex, rowIndex, member.projection,
        member.apiVersion, bodyLimits.maxBytes, bodyLimits.maxNodes,
        bodyLimits.maxDepth, requestLimits.maxPathBytes,
        requestLimits.maxTargetBytes, requestLimits.maxBodyBytes,
        maxIdentityBytes, member.resourceOrigin,
        claim.canonicalRequestCid));
    }));
  });
  return Object.freeze({preview, requests: Object.freeze(requests)});
}

// Re-admit the original bounded Catalog projection from the encrypted Run
// capture, then rebuild each exact prepared request from its Preview row and
// durable claim. A fresh Catalog and mutation grant are still required before
// sending any reconstructed request. A member's recovery entry is either a
// retained Catalog sync (`salesforce-catalog`) or the retained describe of
// exactly its Resource (`salesforce-named-catalog`).
export function recoverCapturedSalesforceSingleRequests({
  moon, recovered, recorded, previewWire, runIdentityCid,
  authoringContextCid, previewLimits, bodyLimits, requestLimits,
  maxMembers, maxRows, maxRetainedBytes, memberIndexes, reserveRecoveryInput,
}: Captured) {
  if (!Array.isArray(recovered?.connectorRecovery) ||
      !Array.isArray(recorded?.members) ||
      (memberIndexes === undefined &&
        recovered.connectorRecovery.length !== recorded.members.length) ||
      recovered.connectorRecovery.length > maxMembers ||
      typeof previewWire !== 'string' ||
      !Number.isSafeInteger(maxRetainedBytes) ||
      maxRetainedBytes < 1) {
    fail('InvalidSalesforceCapturedRequestRecovery');
  }
  let previewBody: Preview | undefined;
  try { previewBody = JSON.parse(previewWire) as Preview; }
  catch { fail('InvalidSalesforceCapturedRequestRecovery'); }
  if (!Array.isArray(previewBody.effects) ||
      previewBody.effects.length !== recorded.members.length) {
    fail('InvalidSalesforceCapturedRequestRecovery');
  }
  const selected = selectedMemberIndexes(memberIndexes,
    recorded.members.length, maxMembers, 'InvalidSalesforceCapturedRequestRecovery');
  const retainedByIndex = new Map<number, CaptureEntry>();
  let originalPosition = 0;
  for (const entry of recovered.connectorRecovery) {
    const index = entry?.memberIndex;
    if (memberIndexes === undefined && index !== originalPosition) {
      fail('InvalidSalesforceCapturedRequestRecovery');
    }
    originalPosition++;
    if (!Number.isSafeInteger(index) || index < 0 ||
        index >= recorded.members.length || retainedByIndex.has(index)) {
      fail('InvalidSalesforceCapturedRequestRecovery');
    }
    retainedByIndex.set(index, entry);
  }
  const catalogs: unknown[] = [];
  const members = selected.map(memberIndex => {
    const entry = retainedByIndex.get(memberIndex);
    if (entry?.memberIndex !== memberIndex ||
        !['salesforce-catalog', 'salesforce-named-catalog']
          .includes(entry.kind) ||
        typeof entry.wire !== 'string') {
      fail('InvalidSalesforceCapturedRequestRecovery');
    }
    const {projection, observation, profile} = restoreCapturedMember({moon, entry,
      invocationCid: previewBody!.invocation_cid, kind: previewBody!.effects[memberIndex].effect_kind,
      resource: previewBody!.effects[memberIndex].write_footprint?.resource_kind,
      maxRetainedBytes, reserveRecoveryInput});
    catalogs.push(observation);
    return Object.freeze({projection, apiVersion: profile.apiVersion,
      resourceOrigin: profile.resourceOrigin, claims: recorded.members[memberIndex].claims});
  });
  // No Catalog decoder or member-profile frame remains active. Drop this
  // duplicate JS Preview forest before the native identity constructor; only
  // the original wire and the retained Catalog/projection outputs continue.
  previewBody = undefined;
  const result = recoverPreparedSalesforceSingleRequests({moon, previewWire,
    runIdentityCid, authoringContextCid, members,
    previewLimits, bodyLimits, requestLimits, maxMembers, maxRows,
    memberIndexes: selected});
  return Object.freeze({...result, catalogs: Object.freeze(catalogs)});
}

function readCaptureProfile(entry: CaptureEntry): CaptureProfile {
  try { return JSON.parse(entry.wire); }
  catch { return fail('InvalidSalesforceCapturedRequestRecovery'); }
}

function restoreCapturedMember({moon, entry, invocationCid, kind, resource,
  profile = readCaptureProfile(entry), maxRetainedBytes, reserveRecoveryInput}:
  Pick<Captured, 'moon' | 'maxRetainedBytes' | 'reserveRecoveryInput'> & Readonly<{
    entry: CaptureEntry; invocationCid: string; kind: string; resource: string | undefined; profile?: CaptureProfile;
  }>) {
  const operation = new Map([
    ['create', 0], ['update', 1], ['upsert', 2],
  ]).get(profile.operation);
  if (operation === undefined ||
      kind !== profile.operation ||
      resource !== profile.resourceName ||
      typeof profile.apiVersion !== 'string' ||
      typeof profile.resourceOrigin !== 'string' ||
      typeof profile.externalTargetField !== 'string' ||
      !Array.isArray(profile.fieldNames) ||
      profile.fieldNames.length === 0 ||
      !profile.fieldNames.every(name => typeof name === 'string')) {
    fail('InvalidSalesforceCapturedRequestRecovery');
  }
  const named = entry.kind === 'salesforce-named-catalog';
  const retained = named ? profile.evidence : profile.catalog;
  // Retained describe bytes are base64 inside the saved wire.
  if (typeof retained?.observationJson !== 'string' ||
      (named && Buffer.byteLength(entry.wire, 'utf8') >
        2 * maxRetainedBytes)) {
    fail('InvalidSalesforceCapturedRequestRecovery');
  }
  const catalog = named ? {observation: recoverNamedSalesforceObservation({
    moon, evidence: retained as NamedRecovery['evidence'], expectedObservationCid: entry.observationCid,
    ...(reserveRecoveryInput === undefined ? {} : {beforeRecover: (evidence, bodies) =>
      reserveRecoveryInput(entry.memberIndex, {evidence, bodies})})})}
    : (reserveRecoveryInput?.(entry.memberIndex, {fallback: true}), recoverRetainedSalesforceCatalog({moon, retained: retained as CatalogRecovery['retained'],
      expectedObservationCid: entry.observationCid, maxRetainedBytes}));
  const binding = JSON.parse(retained.observationJson).binding as ObservationBinding;
  if (binding.resource_origin !== profile.resourceOrigin ||
      binding.run_invocation_cid !== invocationCid) {
    fail('ForeignSalesforceCapturedRequestRecovery');
  }
  const projection = checked(moon.salesforcePrepareWriteProjection(
    catalog.observation, binding.namespace_id, binding.principal,
    binding.environment, binding.connection_revision, binding.org_id,
    binding.site_key, binding.site_generation,
    binding.connector_registration, binding.connector_revision,
    binding.resource_origin, binding.run_invocation_cid,
    binding.dispatch_request_cid, binding.sync_occurrence,
    profile.resourceName, operation, profile.externalTargetField,
    profile.fieldNames, profile.fieldNames.length));
  return {projection, observation: catalog.observation, profile};
}

// New registered applications recover before the first Ledger row is
// prepared. The encrypted Catalog capture holds the same constructed CID
// beside its admitted dispatch key. Native still owns the Preview and the
// decision, and lends the keys in execution order.
export function recoverCheckedSalesforceSingleCatalogWrite({moon, preview, invocationCid, kind,
  resource, rows, recovery, maxRows, maxRetainedBytes, reserveRecoveryInput,
  bodyLimits, requestLimits, maxIdentityBytes}: CheckedCatalog & Readonly<{kind: 'create' | 'update' | 'upsert'}>) {
  if (recovery.memberIndex !== 0 || recovery.kind !== 'salesforce-named-catalog' ||
      typeof reserveRecoveryInput !== 'function' ||
      !Number.isSafeInteger(maxRows) || maxRows < 1 || maxRows > 100_000 ||
      !Number.isSafeInteger(maxRetainedBytes) || maxRetainedBytes < 1 ||
      Buffer.byteLength(recovery.wire, 'utf8') > 2 * maxRetainedBytes ||
      !Number.isSafeInteger(maxIdentityBytes) || maxIdentityBytes < 1 ||
      moon.salesforceRecoveryPreviewMemberCount(preview) !== 1 ||
      rows.length === 0 || rows.length > maxRows ||
      moon.salesforceRecoveryPreviewRowCount(preview, 0) !== rows.length) {
    fail('InvalidSalesforceCapturedRequestRecovery');
  }
  if (!reserveRecoveryInput(recovery.memberIndex)) fail('InstalledEffectRecoveryConstructionUnavailable');
  const profile = readCaptureProfile(recovery);
  const bindings = profile?.requestBindings;
  if (!Array.isArray(bindings) || bindings.length !== rows.length) fail('InvalidSalesforceCapturedRequestRecovery');
  const remaining = new Map<string, string>();
  for (const binding of bindings) {
    if (typeof binding?.dispatchKeyCid !== 'string' || !cidPattern.test(binding.dispatchKeyCid) ||
        typeof binding?.canonicalRequestCid !== 'string' || !cidPattern.test(binding.canonicalRequestCid) ||
        remaining.has(binding.dispatchKeyCid)) fail('InvalidSalesforceCapturedRequestRecovery');
    remaining.set(binding.dispatchKeyCid, binding.canonicalRequestCid);
  }
  const claims = rows.map(({dispatchKeyCid: key}) => {
    const canonicalRequestCid = remaining.get(key);
    if (!remaining.delete(key)) fail('ForeignSalesforceCapturedRequestRecovery');
    return {canonicalRequestCid};
  });
  const {projection, observation} = restoreCapturedMember({moon, entry: recovery, profile,
    invocationCid, kind, resource, maxRetainedBytes,
    reserveRecoveryInput(index, quote) {
      if (!reserveRecoveryInput(index, quote)) fail('InstalledEffectRecoveryConstructionUnavailable');
    },
  });
  const rebuilt = rebuildPreparedRequests({moon, preview,
    members: [{projection, apiVersion: profile.apiVersion, resourceOrigin: profile.resourceOrigin, claims}],
    maxMembers: 1, bodyLimits, requestLimits, maxIdentityBytes},
    (selected, member, ordinal, ...args) => moon.salesforceRecoverSelectedSingleWriteRequest(
      selected, member, ordinal, rows[ordinal].sourceIndex, ...args));
  return {requestRows: rebuilt.requests[0], observation};
}
