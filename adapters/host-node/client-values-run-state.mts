import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import {borrowNodeValuesSettledStop, type NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import {RunObservationRefusal} from './client-values-publication-installation.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {NodeValuesJournal, ScopedFacts} from './client-values-journal-bootstrap.mjs';

type ReadSaved = ReturnType<typeof bindJournalSavedRunRead>;
type Funding = Parameters<ReadSaved>[3];
type Rows = Parameters<ReadSaved>[1];
type DataStamp = Parameters<Parameters<ScopedFacts['read']>[0]>[1];
type RunStateObservation = Readonly<{
  withCurrent<Value extends SynchronousRuntimeData>(use: () => Value): Value;
}> & (Readonly<{wire: string; manifest?: object}> | Readonly<{issue: 'invalid' | 'unavailable'}>);
type AvailableObservation = Extract<RunStateObservation, Readonly<{wire: string}>>;
type SavedStatusSource = Readonly<{
  authorize(): Promise<boolean>;
  refusal<T>(cause: unknown, cancelled: () => T, denied: () => T, changed: () => T, failed: () => T): T;
  claim(): ReturnType<typeof borrowNodeValuesSettledStop> | undefined;
  effectStop?: object;
  waitingStop?: NodeValuesSettledStop['waitingStop'];
  read(rows: Rows, stamp: DataStamp | undefined, sameStamp: (before: DataStamp, after: DataStamp) => boolean,
    acknowledged?: DataStamp): object;
  observe(snapshot: object, at: bigint): Promise<AvailableObservation>;
  current(evidence: RunStateObservation): void;
  stage(evidence: RunStateObservation, write: () => void): void;
  rollback(): void;
  fundBody: Funding['body'];
  fundDecode: Funding['run'];
  fundSubmission: Funding['submission'];
  fundEncode: Funding['nested'];
}>;
type StatusResult = Readonly<{wire: string}> | Readonly<{kind: 'refused' | 'cancelled' | 'state'; code: string; cause: unknown}>;
type Runtime = Readonly<{
  clientRestoreJournalSavedRunState(saved: object): unknown;
  clientNodeSavedRunStatusReadError(issue: unknown): unknown;
  clientNodeStatusRun(journal: ScopedFacts, source: SavedStatusSource,
    fund: Operation['commonStatus']['fund'], release: () => Promise<void>, readOnly: boolean,
    confirmUnclaimedStart: boolean): Promise<StatusResult>;
}>;
type RetainedRunState =
  | Readonly<{kind: 'retained'; wire: string}>
  | Readonly<{kind: 'invalid' | 'unavailable'}>;
type Operation = Readonly<{
  ref: WireRunRef;
  authorize(): boolean | PromiseLike<boolean>;
  current(): boolean;
  observe(saved: object, retained: RetainedRunState | undefined, at: bigint,
    stopped: ReturnType<SavedStatusSource['claim']>): RunStateObservation | PromiseLike<RunStateObservation>;
  observeSelectedRows?(returned: number): void;
  fund: Funding;
  settled?: NodeValuesSettledStop;
  effectStop?: object;
  readOnly?: true;
  commonStatus: Readonly<{signal?: AbortSignal; release(): Promise<void>; settle(issued: boolean): void;
    confirm(): void; fund(retained: bigint, working: bigint): boolean}>;
}>;

const fail = (code: string) => Object.assign(new Error(code), {code});

export function bindNodeValuesRunState(moon: unknown,
  journal: Pick<NodeValuesJournal, 'scopedFacts' | 'publisherInstallation'>,
  confirmUnclaimedStart = false) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientRestoreJournalSavedRunState !== 'function' || typeof runtime.clientNodeStatusRun !== 'function') {
    throw fail('RunStateObservationUnavailable');
  }
  const readSaved = bindJournalSavedRunRead(moon, runtime.clientNodeSavedRunStatusReadError);
  const originalJournal = journal.scopedFacts;
  const {policy} = journal.publisherInstallation(moon);
  function restoreUnpublished(saved: object): RetainedRunState | undefined {
    const restored = runtime.clientRestoreJournalSavedRunState(saved);
    if (runtimeIsError(restored)) {
      return Object.freeze({kind: runtimeField(restored, 0) === 4 ? 'unavailable' : 'invalid'});
    }
    const wire = runtimeUnboxedReferenceOption(checked(restored)) as string | undefined;
    return wire === undefined ? undefined : Object.freeze({kind: 'retained', wire});
  }
  return async ({ref: originalRef, current, authorize, observe, observeSelectedRows, fund, settled, effectStop, readOnly,
    commonStatus}: Operation): Promise<WireRunState> => {
    if (policy === undefined) throw fail('RunStateObservationUnavailable');
    const ref = Object.freeze({...originalRef});
    const claim = () => settled === undefined ? undefined : borrowNodeValuesSettledStop(settled, ref);
    const {signal, release, settle, confirm, fund: fundStatus} = commonStatus;
    let saved: (ReturnType<ReadSaved> & Readonly<{retained?: RetainedRunState}>) | undefined;
    let savedStamp: DataStamp | undefined;
    let stopped: ReturnType<SavedStatusSource['claim']>;
    let issued = false;
    let returnedRows = 0;
    const countRunRows = observeSelectedRows === undefined ? undefined : (returned: number) => {
      returnedRows += returned;
    };
    const result = await runtime.clientNodeStatusRun(originalJournal, {
      authorize: async () => {
        signal?.throwIfAborted();
        if (await authorize() !== true) return false;
        if (saved === undefined) stopped = claim();
        return true;
      },
      refusal(cause, cancelled, denied, changed, failed) {
        if (!issued && signal?.aborted === true) return cancelled();
        return cause instanceof RunObservationRefusal ? {denied, changed}[cause.kind]() : failed();
      },
      claim,
      effectStop,
      waitingStop: settled?.waitingStop,
      read: (rows, stamp, sameStamp, acknowledged) => {
        if (saved !== undefined && stamp !== undefined) {
          // Common confirms this known COMMIT from the successor's stamp.
          // An absent or changed stamp still needs the complete row decode.
          if (acknowledged !== undefined && sameStamp(acknowledged, stamp)) {
            if (!current()) throw new RunObservationRefusal('denied');
            return saved.snapshot;
          }
          if (savedStamp !== undefined && sameStamp(savedStamp, stamp)) return saved.snapshot;
        }
        const selected = readSaved(ref, rows, current, fund, policy, undefined, countRunRows);
        const retained = selected.supported || settled !== undefined ? undefined : restoreUnpublished(selected.original);
        if (settled === undefined && !selected.supported && retained?.kind !== 'retained') {
          throw fail('ClientOperationUnavailable');
        }
        saved = {...selected, retained};
        savedStamp = stamp;
        return selected.snapshot;
      },
      observe: async (snapshot, at) => {
        if (saved?.snapshot !== snapshot) throw fail('RunStateObservationUnavailable');
        const {original} = saved;
        const retained = settled === undefined ? saved.retained ?? restoreUnpublished(original) : undefined;
        const observation = await observe(original, retained, at, stopped);
        if ('issue' in observation) return observation.withCurrent(() => {
          throw fail(observation.issue === 'unavailable' ? 'ClientOperationUnavailable' : 'RunStateObservationUnavailable');
        });
        return observation;
      },
      current: evidence => {
        if (issued) {
          confirm();
          claim();
        }
        evidence.withCurrent(() => undefined);
      },
      stage: (evidence, write) => evidence.withCurrent(() => {
        claim();
        write();
        settle(true);
        issued = true;
        return undefined;
      }),
      rollback: () => {
        issued = false;
        settle(false);
      },
      fundBody: fund.body,
      fundDecode: fund.run,
      fundSubmission: fund.submission,
      fundEncode: fund.nested,
    }, fundStatus, async () => {
      try {await release();}
      finally {saved = savedStamp = stopped = undefined;}
    }, readOnly === true, confirmUnclaimedStart);
    if ('wire' in result) {
      const state = Object.freeze(JSON.parse(result.wire) as WireRunState);
      if (returnedRows > 0) observeSelectedRows?.(returnedRows);
      return state;
    }
    if (result.kind === 'cancelled') signal?.throwIfAborted();
    if (result.kind === 'state') throw Object.assign(new Error(result.code, {cause: result.cause}), {code: result.code});
    if (result.cause !== undefined) throw result.cause;
    throw fail(result.code);
  };
}
