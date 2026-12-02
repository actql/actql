import {checked} from '../host-common/runtime-result.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {prepareNodeValuesPublicationDatabase} from './client-values-publication-bootstrap.mjs';

type Database = ReturnType<ReturnType<typeof prepareNodeValuesPublicationDatabase>['open']>;
type WriteRows = Parameters<Parameters<Database['store']['write']>[0]>[0];
type ReadRows = Parameters<Parameters<Database['store']['read']>[0]>[0];
type Key = Readonly<{namespace: string; key: string}>;
type Ref = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type ScopedIndex = Readonly<Ref & {point: Key; identity: string; pointer: Uint8Array; wire: string}>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Visitor = (namespace: string, key: string, body: Uint8Array, exclusive: boolean) => boolean;
type Runtime = Readonly<{
  clientWithNodeLocalPublicationCommit(validation: object, schemas: readonly string[], bindings: readonly object[],
    maxWireBytes: number, maxNodes: number, maxDepth: number,
    consume: (original: object, key: string, namespaceId: string, authorityScopeCid: string,
      runDefinitionCid: string, identity: string, pointer: Uint8Array, wire: string) => boolean): unknown;
  clientVisitNodeLocalPublicationCommitRows(plan: object, visit: Visitor): unknown;
}>;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

// Execute one checked Common plan on the adopted AQLP connection. The
// confirmation path cannot write and never puts material or an index again.
export function bindNodeValuesPublicationCommit(moon: unknown, database: Database, requireCurrent: () => undefined,
  authorize: (stage: 'commit' | 'return_committed') => undefined) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientWithNodeLocalPublicationCommit !== 'function' ||
      typeof runtime.clientVisitNodeLocalPublicationCommitRows !== 'function')
    return fail('ClientNodeValuesPublicationCommitUnavailable');
  const physical = database.observePhysical();
  const store = database.store;
  const current = () => {
    requireCurrent();
    if (database.observePhysical() !== physical) fail('PublicationStoreOwnershipLost');
  };
  function originals(rows: ReadRows, index: ScopedIndex, sealed: readonly SealedNodeValuesPayload[]): void {
    current();
    if (rows.observe({kind: 'key', key: {namespace: 'metadata_deletion_fences', key: index.point.key}}) !== undefined)
      fail('PublicationStoreOriginalChanged');
    for (const payload of sealed) {
      const reservation = rows.reservation(payload.point);
      if (reservation?.bytes !== payload.physical.size || reservation.objects !== 1n ||
          !rows.matchExact([{key: payload.point, ...payload.row}])) fail('PublicationStoreOriginalChanged');
      payload.physical.assertCurrent();
    }
  }
  function commitOriginal(plan: object, index: ScopedIndex, sealed: readonly SealedNodeValuesPayload[]) {
    function visits(consume: (record: Key, body: Uint8Array, exclusive: boolean) => void): void {
      let physicalFailure: Readonly<{cause: unknown}> | undefined;
      const result = runtime.clientVisitNodeLocalPublicationCommitRows(plan, (namespace, key, body, exclusive) => {
        try {
          consume({namespace, key}, body, exclusive);
          return true;
        } catch (cause) {
          physicalFailure = {cause};
          return false;
        }
      });
      if (physicalFailure !== undefined) throw physicalFailure.cause;
      checked(result);
    }
    function stage(rows: WriteRows): undefined {
      originals(rows, index, sealed);
      if (rows.observe({kind: 'key', key: index.point}) !== undefined) fail('PublicationIndexConflict');
      visits((key, body, exclusive) => {
        if (!exclusive && rows.observe({kind: 'key', key}) !== undefined) {
          if (!rows.matchExact([{key, revision: 0n, body}])) fail('PublicationStoreOriginalChanged');
        } else {
          rows.insert(key, body);
        }
      });
      for (const payload of sealed) payload.physical.assertCurrent();
      current();
      return undefined;
    }
    let recovered = false;
    try {
      store.write(stage);
    } catch (cause) {
      if ((cause as {code?: unknown} | undefined)?.code !== 'LocalSqliteStoreCommitOutcomeUnknown') throw cause;
      try {
        store.read(rows => {
          originals(rows, index, sealed);
          visits((key, body) => {
            if (!rows.matchExact([{key, revision: 0n, body}])) fail('PublicationStoreOriginalChanged');
          });
          current();
          return undefined;
        });
      } catch {
        throw cause;
      }
      recovered = true;
    }
    current();
    authorize('return_committed');
    return Object.freeze({key: index.point.key, recovered});
  }

  let acknowledged: Readonly<{index: ScopedIndex; sealed: readonly SealedNodeValuesPayload[]}> | undefined;
  function confirmCommittedOriginal(ref: Ref) {
    if (acknowledged === undefined) return fail('PublicationStoreOriginalChanged');
    const {index, sealed} = acknowledged;
    if (ref.namespaceId !== index.namespaceId || ref.authorityScopeCid !== index.authorityScopeCid ||
        ref.runDefinitionCid !== index.runDefinitionCid) return fail('PublicationStoreOriginalChanged');
    current();
    authorize('return_committed');
    return store.read(rows => {
      originals(rows, index, sealed);
      if (!rows.matchExact([
        {key: index.point, revision: 0n, body: index.pointer},
        {key: {namespace: 'publication_contract', key: index.identity}, revision: 0n, body: Buffer.from(index.wire, 'utf8')},
      ])) return fail('PublicationStoreOriginalChanged');
      current();
      return index.identity;
    });
  }

  function commit(validation: object, schemas: readonly string[], sealed: readonly SealedNodeValuesPayload[],
    limits: WireLimits) {
    current();
    authorize('commit');
    let original: ScopedIndex | undefined;
    let observation: ReturnType<typeof commitOriginal> | undefined;
    let failure: Readonly<{cause: unknown}> | undefined;
    const result = runtime.clientWithNodeLocalPublicationCommit(validation, schemas, sealed.map(payload => payload.binding),
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
      (plan, key, namespaceId, authorityScopeCid, runDefinitionCid, identity, pointer, wire) => {
        try {
          original = {
            point: {namespace: 'public_index', key}, namespaceId, authorityScopeCid, runDefinitionCid, identity, pointer, wire,
          };
          observation = commitOriginal(plan, original, sealed);
          return true;
        } catch (cause) {
          failure = {cause};
          return false;
        }
      });
    if (failure !== undefined) throw failure.cause;
    checked(result);
    if (observation === undefined || original === undefined) return fail('ClientNodeValuesPublicationCommitUnavailable');
    acknowledged = Object.freeze({index: original, sealed});
    return observation;
  }
  return Object.freeze({commit, confirmCommittedOriginal});
}
