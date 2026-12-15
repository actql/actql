import {checked} from '../host-common/runtime-result.mjs';
import {runtimeField, runtimeIsError, runtimeIsOk} from '../host-common/compiler-binding.generated.mjs';
import type {NodeCommitValidation} from '../host-common/runtime-publication-validation-control.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {NodeValuesPublicationDatabase} from './ordinary-values-journal-adoption.mjs';

type Database = NodeValuesPublicationDatabase;
type Ref = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
declare const committedPublication: unique symbol;
type CommittedPublication = Readonly<{[committedPublication]: true}>;
type CommitReply = Readonly<{original: CommittedPublication; key: string; recovered: boolean}>;
type PublicationWriteErrors = Readonly<{clientNodePublicationWriteError(issue: unknown): unknown}>;
type ApplyCommit = (validation: object, first: object, originalStore: object, schemas: readonly string[],
  sealed: readonly SealedNodeValuesPayload[], maxWireBytes: number, maxNodes: number, maxDepth: number,
  store: Database['store'], current: () => void, authorizeCommit: () => void, authorizeReturn: () => void,
  publicationAccountCurrent: () => boolean) => unknown;
type Runtime = PublicationWriteErrors & Readonly<{
  clientWithNodeLocalPublicationCommit: ApplyCommit;
  clientWithNodeRetainedPublicationCommit: ApplyCommit;
  clientConfirmNodeLocalPublication(original: CommittedPublication, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, store: Database['store'], current: () => void, authorizeReturn: () => void): unknown;
}>;

export function checkedNodePublicationWrite(runtime: PublicationWriteErrors, result: unknown): unknown {
  if (runtimeIsOk(result)) return runtimeField(result, 0);
  if (runtimeIsError(result)) throw runtime.clientNodePublicationWriteError(runtimeField(result, 0));
  return checked(result);
}

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

export function bindNodeValuesPublicationCommit(moon: unknown, database: Database,
  first: object, originalStore: object, requireCurrent: () => undefined,
  authorize: (stage: 'commit' | 'return_committed') => undefined, publicationAccountCurrent: () => boolean = () => true) {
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
    commit(validation: NodeCommitValidation, schemas: readonly string[], sealed: readonly SealedNodeValuesPayload[], limits: WireLimits) {
      const commit = validation.kind === 'program' ? runtime.clientWithNodeLocalPublicationCommit
        : runtime.clientWithNodeRetainedPublicationCommit;
      const {original, key, recovered} = checkedNodePublicationWrite(runtime, checked(commit(
        validation.value, first, originalStore, schemas, sealed, limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
        store, current, () => authorize('commit'), authorizeReturn, publicationAccountCurrent,
      ))) as CommitReply;
      acknowledged = original;
      return Object.freeze({key, recovered});
    },
    confirmCommittedOriginal(ref: Ref) {
      if (acknowledged === undefined) return fail('PublicationStoreOriginalChanged');
      return checkedNodePublicationWrite(runtime, runtime.clientConfirmNodeLocalPublication(
        acknowledged, ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, store, current, authorizeReturn,
      )) as string;
    },
  });
}
