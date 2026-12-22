import {createHash} from 'node:crypto';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {packInstalledRowUpdateRecovery, restoreInstalledRowUpdateMembers,
  unpackInstalledRowUpdateRecovery} from '../../../host-common/installed-row-update-recovery.mjs';
import {borrowOwnedGcsObjectDeleteTarget, ownedGcsObjectRequestCid, prepareRegisteredGcsDeleteFromTarget,
  projectOwnedGcsDeleteRecovery, projectOwnedGcsObjectResponse, registeredGcsDeleteHttp,
  restoreRegisteredGcsDelete, sendOwnedGcsObjectRequest} from '../site/gcs-owned-object-request.mjs';

type Http = Parameters<typeof registeredGcsDeleteHttp>[0];
type Request = ReturnType<typeof restoreRegisteredGcsDelete>;
type OriginalResponse = Parameters<typeof prepareRegisteredGcsDeleteFromTarget>[0]['response'];
type PhysicalResponse = OriginalResponse['observation'] & {headers: OriginalResponse['headers']};
type Send = Parameters<typeof sendOwnedGcsObjectRequest>[0];
type Observation = Parameters<typeof projectOwnedGcsObjectResponse>[1];
type Member = Readonly<{kind: string; effectId: string; memberIndex: number; resource: string;
  mapping: Readonly<{mappingRef: string; mappingCid: string}>}>;
type SelectedMapping = Member['mapping'] & Pick<Member, 'resource'>;
type Entry = Readonly<{request: unknown; requestCid: string}>;
type Recovery = Readonly<{memberIndex: number; kind: string; observationCid: string; wire: string}>;
type Grant = Readonly<{grant: unknown; useId: string}>;
type Read = Readonly<{member: Member; entries: readonly Entry[]; signal?: AbortSignal;
  authorizationForRow(index: number): PromiseLike<Grant>;
  readChild<Value>(authorization: Grant, input: object, index: number, slot: typeof gcsDeleteTargetRead.slot,
    project: (response: PhysicalResponse) => Value, prepareOperations: () => ReadonlyMap<string, unknown>): Value | PromiseLike<Value>;
}>;
type Recovered = Readonly<{members: readonly Member[]; memberIndexes?: readonly number[];
  durable: Readonly<{connectorRecovery: readonly Recovery[]}>;
  recorded: Readonly<{members: readonly Readonly<{claims?: readonly Readonly<{canonicalRequestCid: string}>[]}>[]}>;
  body?: Readonly<{effects?: readonly Readonly<{changes?: readonly Readonly<{
    target_row_identity?: unknown; after?: Readonly<{state?: unknown}>;
  }>[]}>[]}>;
  requestTags?: readonly (readonly string[])[];
}>;
type Limits = Readonly<{maxRequestBytes: number; maxResponseBytes: number; maxProjectionBytes: number;
  maxRecoveryBytes: number; maxRows: number}>;

export const gcsDeleteOperation = 'gcs:object:delete';
export const gcsDeleteTargetRead = Object.freeze({operation: 'gcs:file:read', slot: 'target'});
const recoveryKind = 'gcs-registered-delete';
const invalidRecovery = 'InvalidGcsDeleteRecovery';
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const encode = (value: unknown) => canonicalJson(value, {dataKeys: true});
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(encode(value)).digest('hex');
const isCid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value);

export function createGcsDeleteDriver({moon, binding, secretPath, mapping, catalogCid, limits, siteCurrent}:
  Http & Readonly<{mapping: SelectedMapping; catalogCid: string; limits: Limits; siteCurrent(): void}>) {
  const http = registeredGcsDeleteHttp({moon, binding, secretPath});
  const {maxRequestBytes, maxResponseBytes, maxProjectionBytes, maxRecoveryBytes, maxRows} = limits;
  const logicals = new WeakMap<object, {name: string; requestCid: string; current(): void; request?: Request}>();
  const finalized = new WeakMap<object, string>();
  const logicalCid = (name: string) => cid({operation: gcsDeleteOperation, catalogCid, mappingCid: mapping.mappingCid, name});
  const select = (member: Member) => {
    if (member.kind !== 'delete' || member.resource !== mapping.resource ||
        member.mapping?.mappingRef !== mapping.mappingRef || member.mapping.mappingCid !== mapping.mappingCid) {
      fail('GcsDeleteMappingNotInstalled');
    }
  };
  const memberFacts = ({effectId, memberIndex}: Member) => ({effectId, memberIndex, ...mapping, catalogCid});
  const requestCid = (request: unknown) => logicals.get(request as object)?.requestCid ??
    ownedGcsObjectRequestCid(request as Request, binding);
  const nameOf = (request: unknown) => logicals.get(request as object)?.name ?? http.targetName(request);
  const restoreRows = (member: Member, material: Recovery | undefined,
    rows: unknown, tags: unknown, quote: () => boolean) => {
    select(member);
    if (material?.memberIndex !== member.memberIndex || !quote()) fail(invalidRecovery);
    const saved = unpackInstalledRowUpdateRecovery(material, recoveryKind, maxRecoveryBytes, rows, tags, maxRows,
      invalidRecovery) as {member?: unknown; requests?: unknown} | null;
    if (saved === null || !Array.isArray(saved.requests) || !Array.isArray(tags) ||
        saved.requests.length !== tags.length || encode(saved.member) !== encode(memberFacts(member)) ||
        Object.keys(saved).length !== 2 || encode(saved) !== material?.wire) fail(invalidRecovery);
    return Object.freeze(saved.requests.map((entry: {tag?: unknown; wire?: unknown} | null, index) => {
      const tag = tags[index];
      if (!isCid(tag) || entry === null || typeof entry !== 'object' ||
          Object.keys(entry).length !== 2 || entry.tag !== tag || typeof entry.wire !== 'string') {
        return fail(invalidRecovery);
      }
      const request = restoreRegisteredGcsDelete({moon, binding, wire: entry.wire,
        maxBytes: maxRecoveryBytes, maxProjectionBytes});
      finalized.set(request, tag);
      return request;
    }));
  };
  const recoverRequests = (context: Recovered) => restoreInstalledRowUpdateMembers(context, 1, invalidRecovery,
    ({members, body, recorded, requestTags}, index, material) => {
      const member = members[index];
      const changes = body?.effects?.[index]?.changes;
      const claims = recorded.members[index]?.claims;
      const rows = restoreRows(member, material, changes, requestTags?.[index], () => true);
      if (claims?.length !== rows.length || changes?.length !== rows.length) fail(invalidRecovery);
      for (const [ordinal, request] of rows.entries()) {
        if (claims[ordinal].canonicalRequestCid !== requestCid(request) || changes[ordinal].after?.state !== 'absent' ||
            changes[ordinal]?.target_row_identity !== nameOf(request)) fail(invalidRecovery);
      }
      return rows;
    });
  return Object.freeze({
    kinds: Object.freeze(['delete']), targetRead: gcsDeleteTargetRead,
    registeredCatalogHttp: Object.freeze({secretPath, target: http.target, write: http.write}),
    writeOperation(member: Member) {select(member); return gcsDeleteOperation;},
    prepareRequest({member, value, selector, signal, assertCurrent}: Readonly<{
      member: Member; value?: unknown; selector?: unknown; signal?: AbortSignal; assertCurrent?(): void;
    }>) {
      select(member);
      if (typeof selector !== 'string' || value !== undefined) return fail('GcsInvalidObjectTargetName');
      http.targetForName(selector);
      const current = () => {signal?.throwIfAborted(); assertCurrent?.(); siteCurrent();};
      current();
      const requestCid = logicalCid(selector), request = Object.freeze({});
      logicals.set(request, {name: selector, requestCid, current});
      return Object.freeze({request, requestCid});
    },
    requestFacts(request: unknown) {return {target: nameOf(request)};},
    requestCid,
    capabilityRequestCid(request: unknown) {return logicalCid(nameOf(request));},
    finalizeRequest({request, requestTag}: Readonly<{request: object; requestTag: string}>) {
      const logical = logicals.get(request);
      if (logical?.request === undefined || !isCid(requestTag) || finalized.has(logical.request)) {
        return fail('GcsDeleteFinalizationUnavailable');
      }
      logical.current();
      const physical = logical.request;
      finalized.set(physical, requestTag);
      return Object.freeze({request: physical, requestCid: requestCid(physical)});
    },
    assertRequestFinalized(request: object, requestTag: string) {
      if (!isCid(requestTag) || finalized.get(request) !== requestTag) fail('GcsDeleteRequestTagMismatch');
    },
    async observeTargets({member, entries, signal, authorizationForRow, readChild}: Read) {
      select(member);
      if (entries.length > maxRows || typeof readChild !== 'function') return fail('GcsDeleteTargetReadUnavailable');
      const result = [];
      for (const [row, entry] of entries.entries()) {
        if (requestCid(entry.request) !== entry.requestCid) fail('ForeignGcsObjectRequest');
        const logical = logicals.get(entry.request as object);
        const name = nameOf(entry.request);
        const current = logical?.current ?? siteCurrent;
        current();
        const target = http.targetForName(name);
        const authorization = await authorizationForRow(row);
        current();
        result.push(await readChild(authorization, {grant: authorization.grant, useId: authorization.useId,
          maxResponseBytes, returnRejectedResponse: true, signal, currentBeforeSend: current}, row, gcsDeleteTargetRead.slot,
        ({headers, ...observation}) => {
          const request = prepareRegisteredGcsDeleteFromTarget({moon, binding, name,
            response: {observation, headers}, maxProjectionBytes, current});
          if (logical !== undefined) {
            if (logical.request !== undefined) fail('ForeignGcsObjectRequest');
            logical.request = request;
          }
          const before = borrowOwnedGcsObjectDeleteTarget(request, maxProjectionBytes, binding);
          try {return before.readFor(request);}
          finally {before.retire();}
        }, () => new Map([[gcsDeleteTargetRead.operation, Object.freeze({method: 'GET', path: target.path,
          headers: target.headers, responseHeaders: target.responseHeaders})]])));
        current();
      }
      return result;
    },
    footprint({member}: Readonly<{member: Member}>) {
      select(member);
      return {providerNamespace: 'gcs', resourceKind: 'file', boundaryCid: catalogCid};
    },
    recoveryEntry({member, entries, registeredRequestTags}: Readonly<{member: Member;
      entries?: readonly Entry[]; registeredRequestTags?: readonly string[];
    }>) {
      select(member);
      if (entries === undefined || entries.length > maxRows ||
          registeredRequestTags !== undefined && registeredRequestTags.length !== entries.length) return fail(invalidRecovery);
      let retained = 0;
      const requests = entries.map(({request, requestCid: originalCid}, index) => {
        const tag = finalized.get(request as object);
        if (!isCid(tag) || requestCid(request) !== originalCid ||
            registeredRequestTags !== undefined && tag !== registeredRequestTags[index]) return fail(invalidRecovery);
        const {wire} = projectOwnedGcsDeleteRecovery(request as Request, binding, maxRecoveryBytes - retained);
        retained += Buffer.byteLength(wire);
        return {tag, wire};
      });
      return packInstalledRowUpdateRecovery(recoveryKind, {member: memberFacts(member), requests},
        maxRecoveryBytes, 'GcsDeleteRecoveryLimit');
    },
    recoverRequests, recoverMemberRequests: recoverRequests,
    recoverRegisteredCatalog({member, rows, recovery, reserveRecoveryInput}: Readonly<{
      member: Member; rows: readonly Readonly<{dispatchKeyCid: string}>[]; recovery: Recovery;
      reserveRecoveryInput(index: number): boolean;
    }>) {
      return {requestRows: restoreRows(member, recovery, rows, rows.map(row => row.dispatchKeyCid),
        () => reserveRecoveryInput(member.memberIndex)), observation: undefined};
    },
    send({request, ...input}: Omit<Send, 'maxRequestBytes' | 'maxResponseBytes'>) {
      http.write(request);
      return sendOwnedGcsObjectRequest({...input, request, maxRequestBytes, maxResponseBytes});
    },
    project({request, observation}: Readonly<{request: Request; observation: Observation}>) {
      return projectOwnedGcsObjectResponse(request, observation, maxProjectionBytes);
    },
  });
}
