// Provider meaning over the existing row Effect: complete Native request and
// target projection, separate metadata read authority and exactly one physical
// update. Preview, approval, durable claims, Unknown and cleanup stay in Host.
import {createHash} from 'node:crypto';
import {types as nodeTypes} from 'node:util';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {admitCheckpointPhysicalRead} from '../../../host-common/checkpoint-approval.mjs';
import {assertInstalledRowUpdateClaim, installedRowUpdateRequestWires, packInstalledRowUpdateRecovery,
  restoreInstalledRowUpdateMembers,
  unpackInstalledRowUpdateRecovery} from '../../../host-common/installed-row-update-recovery.mjs';
import {createHubSpotUpdateRequestAdapter} from './hubspot-update-request.mjs';
import {createHubSpotUpdateObservationAdapter} from './hubspot-update-observations.mjs';
import {HUBSPOT_ACCOUNT_DETAILS_OPERATION} from '../site/hubspot-account-read.mjs';
import {HUBSPOT_PROPERTIES_READ_OPERATION} from '../site/hubspot-properties-operation.mjs';
import {HUBSPOT_OBJECT_BATCH_READ_OPERATION} from '../site/hubspot-target-read.mjs';
import type {RowEffectMember, RowEffectKind} from '../../../../packages/local-node/connector-installation.js';
import type {HubSpotUpdateMember, InstalledHubSpotUpdateMapping} from './hubspot-update-request.mjs';
import type {HubSpotReadAuthorization, HubSpotReadSlot, HubSpotUpdateCurrent} from './hubspot-update-observations.mjs';
import type {createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import type {RegisteredCatalogHttp, SavedEffectRequest} from '../../../host-node/installed-row-effect.mjs';

type Member = RowEffectMember<'update'>;
type RecoveryMember = HubSpotUpdateMember & Pick<Member, 'effectId' | 'memberIndex'>;
type Installed = InstalledHubSpotUpdateMapping & Readonly<{fields: readonly string[]}>;
type Requests = ReturnType<typeof createHubSpotUpdateRequestAdapter>;
type ObservationAdapter = ReturnType<typeof createHubSpotUpdateObservationAdapter>;
type DescribeInputs = Parameters<ObservationAdapter['describe']>[0];
type Native = Readonly<{
  hubspotRecheckRecordBatch(request: unknown, catalog: unknown, maxProperties: number): unknown;
  hubspotRecordBatchBody(request: unknown): string;
  hubspotPropertyCatalogObjectType(catalog: unknown): string;
  hubspotRequireHttpUpdateOrigin(current: unknown, expected: string): void;
  hubspotHttpUpdateRequest(objectType: string, body: string,
    maxBytes: number, checkCurrent: () => void): UpdateRequest;
  hubspotProjectHttpUpdate(request: unknown, status: number, body: Uint8Array,
    maxBytes: number, maxNodes: number, maxDepth: number, maxRows: number, target: () => unknown): UpdateProjection;
}>;
type Physical = Readonly<{
  issueReadGrant(facts: Readonly<{operation: string; decision: unknown; resource: string;
    runInvocationCid: string; dispatchRequestCid: string; maxUses: number}>): unknown;
  admitCheckpointEffectTargetRead(decision: unknown, binding: Readonly<Record<string, unknown>>, operation: string): unknown;
}>;
type Authorize = Awaited<ReturnType<typeof createLocalAuthorizationGate>>['authorize'];
type Control = <Args extends readonly unknown[], Result>(receiver: unknown, project: (...args: Args) => Result,
  args: Args, capacity?: unknown) => Result;
type ControlConstruction = Control & Readonly<{grant?: Control}>;
type DriverOptions = Readonly<{moon: unknown; site: unknown; authorization: unknown; connection: string; origin: string;
  portalId: string; connectorId: string; siteBindingCid: string; generationCid: string; secretPath: string;
  installedFor(member: Member): Installed | undefined; metadataResources: object; requestLimits: object; readLimits: object;
  writeLimits: object; maxRows: number; maxMembers: number; maxRecoveryBytes: number; requestRecheckCapacity: unknown;
  requestValidation?: Parameters<typeof createHubSpotUpdateObservationAdapter>[0]['requestValidation']}>;
type WritePolicy = Readonly<{maxResponseBytes: number; maxNodes: number; maxDepth: number;
  maxRows: number; maxRequestBytes: number}>;
type UpdateRequest = Readonly<{method: string; path: string; query: readonly (readonly [string, string])[];
  headers: readonly (readonly [string, string])[]; body: string; responseHeaders: readonly string[]}>;
type UpdateProjection = Readonly<{kind: 'unclassified-response'} |
  {kind: 'typed-success-response'; outcome: Readonly<{state: 'applied'; action: 'updated'; result: Readonly<{id: string}>}>}>;
type UpdateObservation = Readonly<{body: Uint8Array; statusCode: number}>;
type CurrentFrame = Readonly<{original: Installed; member: Member; runInvocationCid: string; dispatchRequestCid: string;
  controlConstruction?: ControlConstruction}>;
type ScopedMember = Omit<CurrentFrame, 'original'> & Readonly<{
  signal?: AbortSignal; targetAuthorization?(rowIndex: number): HubSpotReadAuthorization | PromiseLike<HubSpotReadAuthorization>}>;
type TransportOptions = Pick<DescribeInputs, 'readChild' | 'readTarget' | 'signal'>;
type Describe = ScopedMember & TransportOptions;
type Entry = Readonly<{request: unknown; requestCid: string}>;
type CurrentWithEntries = Readonly<{member: Member; current: HubSpotUpdateCurrent; entries: readonly Entry[];
  controlConstruction?: ControlConstruction}>;
type ObserveTargets = CurrentWithEntries & TransportOptions &
  Readonly<{authorizationForRow: NonNullable<ScopedMember['targetAuthorization']>}>;
type Claims = Parameters<typeof assertInstalledRowUpdateClaim>[2];
type Changes = Parameters<typeof assertInstalledRowUpdateClaim>[3];
type Saved = NonNullable<Parameters<typeof unpackInstalledRowUpdateRecovery>[0]> & Readonly<{memberIndex: number}>;
type RecoveryContext = Readonly<{members: readonly RowEffectMember<RowEffectKind>[];
  recorded: Readonly<{members: readonly Readonly<{claims?: Claims}>[]}>;
  durable: Readonly<{connectorRecovery: readonly Saved[]}>; memberIndexes?: readonly number[];
  body?: Readonly<{effects?: readonly Readonly<{changes?: Changes}>[]}>;
  requestTags?: readonly (readonly string[])[]}>;
type Recovery = Readonly<{version: unknown; binding: unknown; member: unknown; requests: readonly unknown[]}>;
type RegisteredRecovery = Readonly<{member: RecoveryMember;
  rows: readonly Readonly<{sourceIndex: number; dispatchKeyCid: string}>[];
  savedRequest(ordinal: number): SavedEffectRequest | undefined}>;

export const HUBSPOT_INSTALLED_UPDATE_OPERATION = 'hubspot:objects:batch-update';
export const HUBSPOT_UPDATE_TARGET_VERSION = 'actql-installed-hubspot-effect-target-read/0.1';
export const hubspotUpdatePathFixedBytes = '/crm/v3/objects//batch/update'.length;
const recoveryKind = 'hubspot-update-requests';
const recoveryVersion = 'actql-installed-hubspot-update-recovery/0.1';
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const encode = (value: unknown) => canonicalJson(value, {dataKeys: true});
const wireCid = (wire: string) => 'sha256:' + createHash('sha256').update(wire).digest('hex');
const cid = (value: unknown) => wireCid(encode(value));
const isCid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value);
const positive = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0 && (value as number) <= 2147483647;
const memberFacts = (member: RecoveryMember) => Object.freeze({effectId: member.effectId, memberIndex: member.memberIndex,
  kind: member.kind, resource: member.resource, mappingRef: member.mapping?.mappingRef,
  mappingCid: member.mapping?.mappingCid});
const capture = <Name extends string,>(receiver: unknown, names: readonly Name[]) => {
  if (!receiver || nodeTypes.isProxy(receiver)) fail('InvalidHubSpotUpdateDriver');
  return Object.freeze(Object.fromEntries(names.map(name => {
    const field = Object.getOwnPropertyDescriptor(receiver, name);
    if (!field || !Object.hasOwn(field, 'value') || typeof field.value !== 'function' ||
        nodeTypes.isProxy(field.value) || nodeTypes.isAsyncFunction(field.value)) fail('InvalidHubSpotUpdateDriver');
    return [name, (...args: unknown[]) => Reflect.apply(field.value, receiver, args)];
  }))) as Readonly<Record<Name, (...args: unknown[]) => unknown>>;
};

export function hubspotUpdateDriver({moon, site, authorization, connection, origin, portalId, connectorId,
  siteBindingCid, generationCid, secretPath, installedFor, metadataResources, requestLimits, readLimits, writeLimits,
  maxRows, maxMembers, maxRecoveryBytes, requestRecheckCapacity, requestValidation}: DriverOptions) {
  if (typeof connection !== 'string' || !connection || !isCid(siteBindingCid) || !isCid(generationCid) ||
      typeof secretPath !== 'string' || !secretPath ||
      !positive(maxRows) || maxRows > 100 || !positive(maxMembers) || !positive(maxRecoveryBytes) ||
      typeof installedFor !== 'function' || !metadataResources || nodeTypes.isProxy(metadataResources)) {
    fail('InvalidHubSpotUpdateDriver');
  }
  const resources = {} as Record<'account' | 'properties', string>;
  for (const key of ['account', 'properties'] as const) {
    const field = Object.getOwnPropertyDescriptor(metadataResources, key);
    if (!field || !Object.hasOwn(field, 'value') || typeof field.value !== 'string' || !field.value) {
      fail('InvalidHubSpotUpdateDriver');
    }
    resources[key] = field.value;
  }
  if (resources.account === resources.properties) fail('InvalidHubSpotUpdateDriver');
  Object.freeze(resources);
  const physical = capture(site, ['issueReadGrant', 'admitCheckpointEffectTargetRead']) as Physical;
  // Authorization is asynchronous by contract; capture the original receiver
  // rather than treating its pending result as a synchronous native resource.
  const gate = Object.getOwnPropertyDescriptor(authorization ?? {}, 'authorize');
  if (!gate || !Object.hasOwn(gate, 'value') || typeof gate.value !== 'function' ||
      nodeTypes.isProxy(gate.value)) fail('InvalidHubSpotUpdateDriver');
  const authorize = (...args: Parameters<Authorize>): ReturnType<Authorize> => Reflect.apply(gate.value, authorization, args);
  const native = capture(moon, ['hubspotRecheckRecordBatch', 'hubspotRecordBatchBody',
    'hubspotPropertyCatalogObjectType', 'hubspotRequireHttpUpdateOrigin', 'hubspotHttpUpdateRequest',
    'hubspotProjectHttpUpdate']) as Native;
  const responsePolicy = Object.freeze(Object.fromEntries(['maxResponseBytes', 'maxNodes', 'maxDepth', 'maxRows', 'maxRequestBytes']
    .map(name => [name, Object.getOwnPropertyDescriptor(writeLimits ?? {}, name)?.value]))) as WritePolicy;
  if (!Object.values(responsePolicy).every(positive) || responsePolicy.maxRows !== 1) fail('InvalidHubSpotUpdateDriver');
  const maxProperties = Object.getOwnPropertyDescriptor(requestLimits ?? {}, 'maxProperties')?.value;
  if (!positive(maxProperties)) fail('InvalidHubSpotUpdateDriver');
  const requests = createHubSpotUpdateRequestAdapter({moon, origin, portalId, connectorId, installedFor, limits: requestLimits});
  const observations = createHubSpotUpdateObservationAdapter({moon, portalId, installedFor, requests,
    limits: readLimits, maxRows, requestValidation});
  const savedReads = new WeakMap<object, ReturnType<typeof observations.savedReads>>();
  const targetReadLimits = Object.freeze(Object.fromEntries(
    ['maxColumns', 'maxRequestBytes', 'maxRequestNodes', 'maxRequestDepth'].map(name =>
      [name, Object.getOwnPropertyDescriptor(readLimits, name)?.value])));
  const currentFrames = new WeakMap<HubSpotUpdateCurrent, CurrentFrame>();
  const binding = Object.freeze({connectorId, origin, portalId, siteBindingCid, generationCid});
  let occurrence = 0;
  const selected = (member: Member) => {
    const original = installedFor(member);
    if (!original || nodeTypes.isProxy(original) || !Object.isFrozen(original) || member?.kind !== 'update' ||
        original.resource !== member.resource || original.mappingRef !== member.mapping?.mappingRef ||
        original.mappingCid !== member.mapping?.mappingCid || !Array.isArray(original.fields) ||
        !Object.isFrozen(original.fields) || resources.account === member.resource || resources.properties === member.resource) {
      fail('ForeignHubSpotUpdateMapping');
    }
    return original;
  };
  const frame = (member: Member, current: HubSpotUpdateCurrent) => {
    const value = currentFrames.get(current);
    if (!value || value.original !== selected(member) || value.member !== member) fail('ForeignHubSpotUpdateCurrent');
    return value;
  };
  const metadataReader = ({member, runInvocationCid, dispatchRequestCid, signal, controlConstruction,
    targetAuthorization}: ScopedMember) => {
    if (!isCid(runInvocationCid) || !isCid(dispatchRequestCid)) fail('InvalidHubSpotUpdateReadScope');
    const grants = new Map<string, unknown>();
    const resourceFor = (slot: HubSpotReadSlot) => slot === 'account' ? resources.account
      : ['schema', 'schema-before', 'schema-after'].includes(slot) ? resources.properties
      : fail('ForeignHubSpotUpdateReadSlot');
    const decision = async (slot: HubSpotReadSlot) => {
      signal?.throwIfAborted();
      const result = await authorize('acquisition', {connection, resource: resourceFor(slot), operation: 'read'}, {
        subjectCid: cid({binding, member: memberFacts(member), runInvocationCid, dispatchRequestCid, slot}), signal});
      signal?.throwIfAborted();
      if (result?.action !== 'dispatch') fail('HubSpotMetadataReadDenied');
      return result;
    };
    return Object.freeze({
      async verify(slot: HubSpotReadSlot) {
        signal?.throwIfAborted();
        // Target authority is the original same-row grant and physical child's
        // retained current/Checkpoint entry fences, never a metadata decision.
        if (slot !== 'target') await decision(slot);
        signal?.throwIfAborted();
      },
      async authorizationFor(slot: HubSpotReadSlot, rowIndex: number) {
        if (slot === 'target') {
          if (typeof targetAuthorization !== 'function') fail('HubSpotTargetAuthorizationUnavailable');
          return targetAuthorization(rowIndex);
        }
        const operation = slot === 'account' ? HUBSPOT_ACCOUNT_DETAILS_OPERATION : HUBSPOT_PROPERTIES_READ_OPERATION;
        let original = grants.get(operation);
        if (original === undefined) {
          // Same signed scope may recur within a clock tick. Preserve the
          // issuer's existing bound across the three admitted phases.
          const facts = {operation, decision: await decision(slot), resource: resourceFor(slot), runInvocationCid,
            dispatchRequestCid, maxUses: 3 * (slot === 'account' ? maxRows + 1 : 2 * maxRows + 1)};
          original = controlConstruction === undefined ? physical.issueReadGrant(facts)
            : (controlConstruction.grant ?? controlConstruction)(undefined, physical.issueReadGrant, [facts]);
          grants.set(operation, original);
        }
        if (occurrence >= Number.MAX_SAFE_INTEGER) fail('HubSpotReadOccurrenceLimit');
        // Keep the actual issuer original for the shared physical child's
        // purpose/provenance check. A useId envelope is not that original.
        return Object.freeze({originalAuthorization: original,
          useId: dispatchRequestCid + '-hubspot-read-' + occurrence++});
      },
    });
  };
  const checkedSavedRows = (member: RecoveryMember, decoded: unknown, wire: unknown, count: number) => {
    const value = decoded as Recovery | null;
    if (value === null || typeof value !== 'object' || encode(value) !== wire ||
        value.version !== recoveryVersion || Object.keys(value).sort().join(',') !== 'binding,member,requests,version' ||
        encode(value.binding) !== encode(binding) || encode(value.member) !== encode(memberFacts(member)) ||
        !Array.isArray(value.requests) || value.requests.length !== count) fail('InvalidHubSpotUpdateRecovery');
    return value.requests;
  };
  const restore = (context: RecoveryContext) => restoreInstalledRowUpdateMembers(context, maxMembers,
    'InvalidHubSpotUpdateRecovery', ({recorded, members, body, requestTags}, index, saved) => {
      const member = members[index] as Member; selected(member);
      const changes = body?.effects?.[index]?.changes,
        claims = recorded.members[index]?.claims;
      const decoded = unpackInstalledRowUpdateRecovery(saved, recoveryKind, maxRecoveryBytes,
        changes, claims, maxRows, 'InvalidHubSpotUpdateRecovery');
      return Object.freeze(checkedSavedRows(member, decoded, saved?.wire, changes!.length).map((wire, row) => {
        const rebuilt = requests.restore({member, wire, requestTag: requestTags?.[index]?.[row]});
        const facts = requests.requestFacts(rebuilt.request);
        assertInstalledRowUpdateClaim(rebuilt, facts, claims!, changes!, row, 'ForeignHubSpotUpdateRecovery');
        requests.prepareTargetRead(rebuilt.request, targetReadLimits);
        return rebuilt.request;
      }));
    });

  const recoverRegisteredCatalog = ({member, rows, savedRequest}: RegisteredRecovery) => {
    if (member.kind !== 'update' || member.memberIndex !== 0 || rows.length < 1 || rows.length > maxRows) {
      fail('InvalidHubSpotUpdateRecovery');
    }
    const requestRows = rows.map(({dispatchKeyCid}, ordinal) => {
      const approved = savedRequest(ordinal);
      if (approved === undefined) fail('ForeignHubSpotUpdateRecovery');
      const {request} = requests.restoreApproved(member, approved, dispatchKeyCid);
      requests.prepareTargetRead(request, targetReadLimits);
      return request;
    });
    const observation = Object.freeze({});
    savedReads.set(observation, observations.savedReads(member, resources));
    return Object.freeze({requestRows: Object.freeze(requestRows), observation});
  };

  const projectWrite = (request: unknown, current: () => void) => {
    const original = requests.nativeRequest(request);
    return native.hubspotHttpUpdateRequest(requests.objectType(request),
      native.hubspotRecordBatchBody(original), responsePolicy.maxRequestBytes, current);
  };
  const saved = (observation: unknown) => {
    const reads = typeof observation === 'object' && observation !== null ? savedReads.get(observation) : undefined;
    if (reads === undefined) fail('ForeignHubSpotUpdateRecovery');
    return reads;
  };
  const registeredCatalogHttp: RegisteredCatalogHttp = Object.freeze({
    secretPath,
    describe(_resource, observation, _requests, scope) {
      return saved(observation).describe(scope);
    },
    target(request, scope, observation) {
      return saved(observation).target(request, scope);
    },
    write(request, current) {
      const {method, path, body, headers, responseHeaders} = projectWrite(request, current);
      return {method, path, body, headers, responseHeaders};
    },
  });

  return Object.freeze({
    kind: 'update', targetRead: Object.freeze({
      operation: HUBSPOT_OBJECT_BATCH_READ_OPERATION, slot: 'target', accountGrantPurpose: 'read' as const,
    }),
    registeredCatalogHttp,
    operation: HUBSPOT_INSTALLED_UPDATE_OPERATION,
    requestFacts: requests.requestFacts, requestCid: requests.requestCid, capabilityRequestCid: requests.capabilityRequestCid,
    finalizeRequest: requests.finalize, assertRequestFinalized: requests.assertFinalized,
    async describe(options: Describe) {
      const original = selected(options.member), read = metadataReader(options);
      const current = await observations.describe({...options, ...read});
      // Retain only the original scope and control callback needed by later
      // target reads, not Describe's completed physical read closure/signal.
      currentFrames.set(current, {original, member: options.member,
        runInvocationCid: options.runInvocationCid, dispatchRequestCid: options.dispatchRequestCid,
        controlConstruction: options.controlConstruction});
      return current;
    },
    prepareRequest(options: Parameters<Requests['prepare']>[0] & Readonly<{member: Member; current: HubSpotUpdateCurrent}>) {
      frame(options.member, options.current);
      const prepared = requests.prepare(options);
      requests.prepareTargetRead(prepared.request, targetReadLimits);
      return prepared;
    },
    recheckRequests({member, entries, current, controlConstruction}: CurrentWithEntries) {
      frame(member, current);
      const check = () => {for (const entry of entries) checked(native.hubspotRecheckRecordBatch(
        requests.nativeRequest(entry.request), current.catalog, maxProperties));};
      return controlConstruction === undefined ? check() : controlConstruction(undefined, check, [], requestRecheckCapacity);
    },
    observeTargets(options: ObserveTargets) {
      const original = frame(options.member, options.current);
      const read = metadataReader({...original, signal: options.signal, targetAuthorization: options.authorizationForRow});
      return observations.observeTargets({...options, ...read});
    },
    admitTargetReadApproval({member, decision}: Readonly<{member: Member; decision: unknown}>) {
      const original = selected(member), expected = {version: HUBSPOT_UPDATE_TARGET_VERSION,
        site_binding_cid: siteBindingCid, generation_cid: generationCid, effect_id: member.effectId,
        member_index: member.memberIndex, mapping_ref: original.mappingRef, mapping_cid: original.mappingCid,
        resource: original.resource, effect_kind: 'update', key: 'id', fields: original.fields};
      return admitCheckpointPhysicalRead(decision, expected, HUBSPOT_OBJECT_BATCH_READ_OPERATION,
        physical.admitCheckpointEffectTargetRead, 'HubSpotTargetReadApprovalNotAdmitted');
    },
    footprint({member}: Readonly<{member: Member}>) {
      const original = selected(member);
      return Object.freeze({providerNamespace: 'hubspot', resourceKind: 'object',
        boundaryCid: cid({origin, portalId, objectType: native.hubspotPropertyCatalogObjectType(original.catalog)})});
    },
    recoveryEntry({member, entries, registeredRequestTags}: Readonly<{member: Member; entries: readonly Entry[];
      registeredRequestTags?: readonly string[]}>) {
      selected(member);
      if (registeredRequestTags !== undefined) {
        if (registeredRequestTags.length !== entries.length) fail('InvalidHubSpotUpdateRecovery');
        entries.forEach((entry, sourceIndex) => requests.assertFinalized(entry.request, registeredRequestTags[sourceIndex]));
      }
      const wires = installedRowUpdateRequestWires(entries, maxRows, requests,
        'InvalidHubSpotUpdateRecovery', 'ForeignHubSpotUpdateRequest');
      return packInstalledRowUpdateRecovery(recoveryKind, {version: recoveryVersion, binding,
        member: memberFacts(member), requests: wires}, maxRecoveryBytes, 'HubSpotUpdateRecoveryLimit');
    },
    recoverRequests: restore, recoverMemberRequests: restore, recoverRegisteredCatalog,
    prepareUpdateWrite(member: Member, request: unknown, current: HubSpotUpdateCurrent, resourceOrigin: unknown,
      _registration: unknown, signal?: AbortSignal) {
      frame(member, current);
      native.hubspotRequireHttpUpdateOrigin(resourceOrigin, origin);
      const original = requests.nativeRequest(request);
      checked(native.hubspotRecheckRecordBatch(original, current.catalog, maxProperties));
      return projectWrite(request, () => signal?.throwIfAborted());
    },
    project({request, observation}: Readonly<{request: unknown; observation: UpdateObservation}>) {
      const original = requests.nativeRequest(request);
      if (!(observation?.body instanceof Uint8Array) || typeof observation.statusCode !== 'number') {
        fail('InvalidHubSpotWriteObservation');
      }
      return native.hubspotProjectHttpUpdate(original, observation.statusCode, observation.body,
        responsePolicy.maxResponseBytes, responsePolicy.maxNodes, responsePolicy.maxDepth, responsePolicy.maxRows,
        () => requests.requestFacts(request).target);
    },
  });
}
