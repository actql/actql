import {checked} from '../host-common/runtime-result.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {prepareNodeValuesPublicationDatabase} from './client-values-publication-bootstrap.mjs';

type Database = ReturnType<ReturnType<typeof prepareNodeValuesPublicationDatabase>['open']>;
type Ref = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
declare const committedPublication: unique symbol;
type CommittedPublication = Readonly<{[committedPublication]: true}>;
type CommitReply = Readonly<{original: CommittedPublication; key: string; recovered: boolean}>;
type Runtime = Readonly<{
  clientWithNodeLocalPublicationCommit(validation: object, schemas: readonly string[],
    sealed: readonly SealedNodeValuesPayload[], maxWireBytes: number, maxNodes: number, maxDepth: number,
    store: Database['store'], current: () => void, authorizeCommit: () => void, authorizeReturn: () => void): unknown;
  clientConfirmNodeLocalPublication(original: CommittedPublication, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, store: Database['store'], current: () => void, authorizeReturn: () => void): string;
}>;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

export function bindNodeValuesPublicationCommit(moon: unknown, database: Database, requireCurrent: () => undefined,
  authorize: (stage: 'commit' | 'return_committed') => undefined) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientWithNodeLocalPublicationCommit !== 'function')
    return fail('ClientNodeValuesPublicationCommitUnavailable');
  const physical = database.observePhysical();
  const {store} = database;
  const current = () => {
    requireCurrent();
    if (database.observePhysical() !== physical) fail('PublicationStoreOwnershipLost');
  };
  const authorizeReturn = () => authorize('return_committed');
  let acknowledged: CommittedPublication | undefined;
  return Object.freeze({
    commit(validation: object, schemas: readonly string[], sealed: readonly SealedNodeValuesPayload[], limits: WireLimits) {
      const {original, key, recovered} = checked(runtime.clientWithNodeLocalPublicationCommit(
        validation, schemas, sealed, limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
        store, current, () => authorize('commit'), authorizeReturn,
      )) as CommitReply;
      acknowledged = original;
      return Object.freeze({key, recovered});
    },
    confirmCommittedOriginal(ref: Ref) {
      if (acknowledged === undefined) return fail('PublicationStoreOriginalChanged');
      return runtime.clientConfirmNodeLocalPublication(acknowledged, ref.namespaceId, ref.authorityScopeCid,
        ref.runDefinitionCid, store, current, authorizeReturn);
    },
  });
}
