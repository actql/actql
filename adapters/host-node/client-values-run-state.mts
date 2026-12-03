import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, stageSdkDeliveryStoragePlan} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import {borrowNodeValuesSettledStop, type NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import {RunObservationRefusal} from './client-values-publication-installation.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import {bindScopedNodeValuesJournal, type NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type ReadSaved = ReturnType<typeof bindJournalSavedRunRead>;
type Funding = Parameters<ReadSaved>[3];
type Rows = Parameters<ReadSaved>[1];
type DataStamp = Parameters<Parameters<NodeValuesJournal['facts']['read']>[0]>[1];
type RunStateObservation = Readonly<{
  withCurrent<Value extends SynchronousRuntimeData>(use: () => Value): Value;
}> & (Readonly<{wire: string; manifest?: object}> | Readonly<{issue: 'invalid' | 'unavailable'}>);
type AvailableObservation = Extract<RunStateObservation, Readonly<{wire: string}>>;
type SavedStatusSource = Readonly<{
  authorize(): Promise<boolean>;
  refusal<T>(cause: unknown, cancelled: () => T, denied: () => T, changed: () => T, failed: () => T): T;
  claim(): ReturnType<typeof borrowNodeValuesSettledStop> | undefined;
  read(rows: Rows, stamp: DataStamp | undefined, sameStamp: (before: DataStamp, after: DataStamp) => boolean): object;
  pointReader(rows: Rows): (namespace: string, key: string, low: number, high: number,
    present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
    missing: SynchronousRuntimeData) => SynchronousRuntimeData;
  observe(snapshot: object, at: bigint): Promise<AvailableObservation>;
  current(evidence: RunStateObservation): void;
  stage(rows: Parameters<Parameters<NodeValuesJournal['facts']['write']>[0]>[0],
    evidence: RunStateObservation, visit: Parameters<typeof stageSdkDeliveryStoragePlan>[1]): void;
  rollback(): void;
  fundDecode: Funding['run'];
  fundEncode: Funding['nested'];
}>;
type StatusResult = Readonly<{wire: string}> | Readonly<{kind: 'refused' | 'cancelled' | 'state'; code: string; cause: unknown}>;
type Runtime = Readonly<{
  clientRestoreJournalSavedRunState(saved: object): unknown;
  clientNodeStatusRun(journal: ReturnType<typeof bindScopedNodeValuesJournal>, source: SavedStatusSource,
    fund: Operation['commonStatus']['fund'], release: () => Promise<void>, readOnly: boolean): Promise<StatusResult>;
}>;
type RetainedRunState =
  | Readonly<{kind: 'terminal'; wire: string}>
  | Readonly<{kind: 'invalid' | 'unavailable'}>;
type Operation = Readonly<{
  ref: WireRunRef;
  authorize(): boolean | PromiseLike<boolean>;
  current(): boolean;
  observe(saved: object, retained: RetainedRunState | undefined, at: bigint): RunStateObservation | PromiseLike<RunStateObservation>;
  fund: Funding;
  settled?: NodeValuesSettledStop;
  readOnly?: true;
  commonStatus: Readonly<{signal?: AbortSignal; release(): Promise<void>; settle(issued: boolean): void;
    confirm(): void; fund(retained: bigint, working: bigint): boolean}>;
}>;

const fail = (code: string) => Object.assign(new Error(code), {code});

export function bindNodeValuesRunState(moon: unknown,
  journal: Pick<NodeValuesJournal, 'facts' | 'store' | 'publisherInstallation'>) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientRestoreJournalSavedRunState !== 'function' || typeof runtime.clientNodeStatusRun !== 'function') {
    throw fail('RunStateObservationUnavailable');
  }
  const readSaved = bindJournalSavedRunRead(moon);
  const originalJournal = bindScopedNodeValuesJournal(journal);
  const {policy} = journal.publisherInstallation(moon);
  function restoreUnpublished(saved: object): RetainedRunState | undefined {
    const restored = runtime.clientRestoreJournalSavedRunState(saved);
    if (runtimeIsError(restored)) {
      return Object.freeze({kind: runtimeField(restored, 0) === 4 ? 'unavailable' : 'invalid'});
    }
    const wire = runtimeUnboxedReferenceOption(checked(restored)) as string | undefined;
    return wire === undefined ? undefined : Object.freeze({kind: 'terminal', wire});
  }
  return async ({ref: originalRef, current, authorize, observe, fund, settled, readOnly, commonStatus}: Operation): Promise<WireRunState> => {
    if (policy === undefined) throw fail('RunStateObservationUnavailable');
    const ref = Object.freeze({...originalRef});
    const claim = () => settled === undefined ? undefined : borrowNodeValuesSettledStop(settled, ref);
    const {signal, release, settle, confirm, fund: fundStatus} = commonStatus;
    let saved: ReturnType<ReadSaved> | undefined;
    let savedStamp: DataStamp | undefined;
    let issued = false;
    const result = await runtime.clientNodeStatusRun(originalJournal, {
      authorize: async () => {
        signal?.throwIfAborted();
        if (await authorize() !== true) return false;
        if (saved === undefined) claim();
        return true;
      },
      refusal(cause, cancelled, denied, changed, failed) {
        if (!issued && signal?.aborted === true) return cancelled();
        return cause instanceof RunObservationRefusal ? {denied, changed}[cause.kind]() : failed();
      },
      claim,
      read: (rows, stamp, sameStamp) => {
        const selected = saved !== undefined && savedStamp !== undefined && stamp !== undefined &&
          sameStamp(savedStamp, stamp) ? saved : readSaved(ref, rows, current, fund, policy);
        if (!selected.supported) throw fail('ClientOperationUnavailable');
        saved = selected;
        savedStamp = stamp;
        return selected.snapshot;
      },
      pointReader: rows => {
        const read = bindDeliveryStorageRead(rows, fund.body);
        return (namespace, key, low, high, present, missing) => {
          const row = read(namespace, key, [low, high]);
          return row === undefined ? missing : present(row.key, ...row.revision, row.body);
        };
      },
      observe: async (snapshot, at) => {
        if (saved?.snapshot !== snapshot) throw fail('RunStateObservationUnavailable');
        const {original} = saved;
        const retained = settled === undefined ? restoreUnpublished(original) : undefined;
        const observation = await observe(original, retained, at);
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
      stage: (rows, evidence, visit) => evidence.withCurrent(() => {
        claim();
        stageSdkDeliveryStoragePlan(rows, visit);
        settle(true);
        issued = true;
        return undefined;
      }),
      rollback: () => {
        issued = false;
        settle(false);
      },
      fundDecode: fund.run,
      fundEncode: fund.nested,
    }, fundStatus, release, readOnly === true);
    if ('wire' in result) return Object.freeze(JSON.parse(result.wire) as WireRunState);
    if (result.kind === 'cancelled') signal?.throwIfAborted();
    if (result.kind === 'state') throw Object.assign(new Error(result.code, {cause: result.cause}), {code: result.code});
    if (result.cause !== undefined) throw result.cause;
    throw fail(result.code);
  };
}
