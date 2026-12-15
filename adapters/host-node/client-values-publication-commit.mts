import {checked} from '../host-common/runtime-result.mjs';
import {runtimeField, runtimeIsError, runtimeIsOk} from '../host-common/compiler-binding.generated.mjs';
import type {NodeCommitValidation} from '../host-common/runtime-publication-validation-control.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {NodeValuesPublicationDatabase} from './ordinary-values-journal-adoption.mjs';

type Database = NodeValuesPublicationDatabase;
type Ref = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
declare const publicationCommit: unique symbol;
type PublicationCommit = Readonly<{[publicationCommit]: true}>;
type CommitReply = Readonly<{key: string; recovered: boolean}>;
type PublicationAccount = Readonly<{check(): boolean; refusedBeforeCommit(): boolean}>;
type PublicationWriteErrors = Readonly<{clientNodePublicationWriteError(issue: unknown): unknown}>;
type ApplyCommit = (commit: PublicationCommit, validation: object, first: object, originalStore: object, schemas: readonly string[],
  sealed: readonly SealedNodeValuesPayload[], maxWireBytes: number, maxNodes: number, maxDepth: number,
  store: Database['store'], current: () => void, authorizeCommit: () => void, authorizeReturn: () => void,
  publicationAccountCurrent: () => boolean) => unknown;
type Runtime = PublicationWriteErrors & Readonly<{
  clientCreateNodeValuesPublicationCommit(): PublicationCommit;
  clientNodeValuesPublicationCommitStarted(commit: PublicationCommit): boolean;
  clientBeginNodeValuesPublicationCommit(commit: PublicationCommit, current: () => void): void;
  clientFailNodeValuesPublicationCommit(commit: PublicationCommit, cause: unknown): void;
  clientWithNodeLocalPublicationCommit: ApplyCommit;
  clientWithNodeRetainedPublicationCommit: ApplyCommit;
  clientConfirmNodeLocalPublication(commit: PublicationCommit, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, store: Database['store'], current: () => void, authorizeReturn: () => void,
    publicationAccountRefused: () => boolean): unknown;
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
  authorize: (stage: 'commit' | 'return_committed') => undefined, publicationAccount?: PublicationAccount) {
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
  const publicationAccountCurrent = publicationAccount?.check ?? (() => true);
  const publicationAccountRefused = publicationAccount?.refusedBeforeCommit ?? (() => false);
  const original = runtime.clientCreateNodeValuesPublicationCommit();
  return Object.freeze({
    started: () => runtime.clientNodeValuesPublicationCommitStarted(original),
    begin: () => runtime.clientBeginNodeValuesPublicationCommit(original, current),
    fail(cause: unknown): never {
      runtime.clientFailNodeValuesPublicationCommit(original, cause);
      throw cause;
    },
    commit(validation: NodeCommitValidation, schemas: readonly string[], sealed: readonly SealedNodeValuesPayload[], limits: WireLimits) {
      const commit = validation.kind === 'program' ? runtime.clientWithNodeLocalPublicationCommit
        : runtime.clientWithNodeRetainedPublicationCommit;
      const {key, recovered} = checkedNodePublicationWrite(runtime, checked(commit(
        original, validation.value, first, originalStore, schemas, sealed, limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
        store, current, () => authorize('commit'), authorizeReturn, publicationAccountCurrent,
      ))) as CommitReply;
      return Object.freeze({key, recovered});
    },
    confirmCommittedOriginal(ref: Ref) {
      return checkedNodePublicationWrite(runtime, runtime.clientConfirmNodeLocalPublication(
        original, ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, store, current, authorizeReturn,
        publicationAccountRefused,
      )) as string | undefined;
    },
  });
}
