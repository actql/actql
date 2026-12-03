import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import {borrowNodeValuesSettledStop, type NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type ReadSaved = ReturnType<typeof bindJournalSavedRunRead>;
type Funding = Parameters<ReadSaved>[3] & Readonly<{
  state(retainedLow: number, retainedHigh: number, workingLow: number, workingHigh: number): boolean;
  encode?(bytes: number, nodes: number, depth: number): boolean;
}>;
type Rows = Parameters<ReadSaved>[1];
type DataStamp = Parameters<Parameters<NodeValuesJournal['facts']['read']>[0]>[1];
type RuntimeObject = object & Readonly<{then?: never}>;
type ReadPhysical = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  missing: SynchronousRuntimeData) => SynchronousRuntimeData;
type CheckPhysical = (namespace: string, key: string, low: number, high: number, body: Uint8Array) => boolean;
type Runtime = Readonly<{
  clientRestoreJournalSavedRunState(saved: object): unknown;
  clientPrepareNodeRunStateStorageUpdate(
    before: object, beforeMark: DataStamp, currentMark: DataStamp, read: () => object,
    manifest: object | undefined, wire: string, fund: Funding['state'],
    settled: RuntimeObject | undefined, physicalRead: ReadPhysical,
    fundDecode?: Funding['run'], fundEncode?: Funding['encode'],
  ): unknown;
  clientVisitNodeRunStateStorageUpdate(
    update: RuntimeObject, ...visit: Parameters<Parameters<typeof stageSdkDeliveryStoragePlan>[1]>
  ): boolean;
  clientConfirmNodeRunStateStorageUpdate(update: RuntimeObject, acknowledged: DataStamp | undefined,
    observed: DataStamp | undefined, read: () => object, checkOwner: CheckPhysical): unknown;
  clientNodeStatusRead(snapshot: object, stamp: DataStamp | undefined): RuntimeObject;
  clientNodeStatusSameStamp(before: DataStamp, current: DataStamp): boolean;
  clientNodeStatusObservation(wire: string, manifest: object | undefined,
    evidence: RunStateObservation): RuntimeObject;
  clientNodeStatusStage(plan: RuntimeObject,
    ...visit: Parameters<Parameters<typeof stageSdkDeliveryStoragePlan>[1]>): boolean;
  clientNodeStatusCommit(acknowledged: boolean, stamp: DataStamp | undefined, attempt: StatusAttempt | undefined, cause: unknown): RuntimeObject;
  clientNodeStatusOpenAttempt(read: RuntimeObject | undefined): RuntimeObject;
  clientNodeStatusUnit(): RuntimeObject;
  clientNodeStatusClock(sample: bigint): RuntimeObject;
  clientNodeStatusProblem(kind: string, cause: unknown): RuntimeObject;
  clientNodeStatusRun(
    authorize: () => Promise<RuntimeObject>, read: () => RuntimeObject,
    observe: (snapshot: object, at: bigint) => Promise<RuntimeObject>,
    current: (evidence: RunStateObservation) => RuntimeObject,
    release: (evidence: RunStateObservation) => Promise<RuntimeObject>,
    publish: (plan: RuntimeObject, evidence: RunStateObservation) => RuntimeObject,
    readAttempt: (attempt: StatusAttempt, confirm: (read: RuntimeObject) => boolean) => RuntimeObject,
    clock: (monotonic: boolean) => RuntimeObject, fund: Funding['state'], readOnly: boolean,
    finish: (ok: boolean, wireOrCode: string, cause: unknown) => StatusResult,
  ): Promise<StatusResult>;
}>;
type RunStateObservation = Readonly<{
  withCurrent<Value extends SynchronousRuntimeData>(use: () => Value): Value;
}> & (Readonly<{wire: string; manifest?: object}> | Readonly<{issue: 'invalid' | 'unavailable'}>);
type RetainedRunState =
  | Readonly<{kind: 'terminal'; wire: string}>
  | Readonly<{kind: 'invalid' | 'unavailable'}>;
type Operation = Readonly<{
  ref: WireRunRef;
  authorize(): boolean | PromiseLike<boolean>;
  current(): boolean;
  observe(saved: object, retained: RetainedRunState | undefined, at?: bigint): RunStateObservation | PromiseLike<RunStateObservation>;
  fund: Funding;
  settled?: NodeValuesSettledStop;
  readOnly?: true;
  commonStatus?: Readonly<{signal?: AbortSignal; release(): Promise<void>; settle(issued: boolean): void}>;
}>;
type StatusAttempt = Readonly<{primary: unknown}>;
type StatusResult = Readonly<{ok: boolean; wireOrCode: string; cause: unknown}>;

const fail = (code: string) => Object.assign(new Error(code), {code});

// This adapter only stages state already observed by the original authorized
// Publisher or unpublished execution owner. Common compares the originals and
// decides the public revision. A throwing Write can only be observed in Read.
export function bindNodeValuesRunState(moon: unknown,
  journal: Pick<NodeValuesJournal, 'facts' | 'withPublisherInstallation'>) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientRestoreJournalSavedRunState !== 'function' ||
      typeof runtime.clientPrepareNodeRunStateStorageUpdate !== 'function' ||
      typeof runtime.clientVisitNodeRunStateStorageUpdate !== 'function' ||
      typeof runtime.clientConfirmNodeRunStateStorageUpdate !== 'function') {
    throw fail('RunStateObservationUnavailable');
  }
  const readSaved = bindJournalSavedRunRead(moon);
  function restoreUnpublished(saved: object): RetainedRunState | undefined {
    const restored = runtime.clientRestoreJournalSavedRunState(saved);
    if (runtimeIsError(restored)) {
      return Object.freeze({kind: runtimeField(restored, 0) === 4 ? 'unavailable' : 'invalid'});
    }
    const wire = runtimeUnboxedReferenceOption(checked(restored)) as string | undefined;
    return wire === undefined ? undefined : Object.freeze({kind: 'terminal', wire});
  }
  return async ({ref: originalRef, current, authorize, observe, fund, settled, readOnly, commonStatus}: Operation): Promise<WireRunState> => {
    const ref = Object.freeze({...originalRef});
    const assertCurrent = () => {
      if (current() !== true) throw fail('RunStateAccessDenied');
      if (settled !== undefined) borrowNodeValuesSettledStop(settled, ref);
    };
    const withRead = <Value extends SynchronousRuntimeData>(rows: Rows,
      use: (read: () => ReturnType<ReadSaved>) => Value) =>
      journal.withPublisherInstallation(moon, (_, policy) => {
        rows.matchExact([]);
        assertCurrent();
        if (policy === undefined) throw fail('RunStateObservationUnavailable');
        return use(() => readSaved(ref, rows, current, fund, policy));
      });
    if (commonStatus !== undefined) {
      if (typeof runtime.clientNodeStatusRun !== 'function' || settled !== undefined)
        throw fail('RunStateObservationUnavailable');
      const {signal, release, settle} = commonStatus;
      const originals = new WeakMap<object, object>();
      let cached: Readonly<{saved: ReturnType<ReadSaved>; stamp: DataStamp}> | undefined;
      let issued = false;
      const resultProblem = (cause: unknown, fallback: string) => {
        const code = (cause as {code?: unknown} | undefined)?.code;
        return runtime.clientNodeStatusProblem(!issued && signal?.aborted ? 'cancelled' :
          code === 'RunStateAccessDenied' ? 'access' :
          code === 'RunStateObservationChanged' ? 'changed' : fallback, cause);
      };
      const readOriginal = (rows: Rows, stamp: DataStamp | undefined) => withRead(rows, read => {
        const saved = cached !== undefined && stamp !== undefined &&
          runtime.clientNodeStatusSameStamp(cached.stamp, stamp) ? cached.saved : read();
        if (!saved.supported) throw fail('ClientOperationUnavailable');
        if (stamp !== undefined) cached = {saved, stamp};
        originals.set(saved.snapshot, saved.original);
        return runtime.clientNodeStatusRead(saved.snapshot, stamp);
      });
      const result = await runtime.clientNodeStatusRun(
        async () => {
          try {
            signal?.throwIfAborted();
            return await authorize() === true ? runtime.clientNodeStatusUnit() :
              runtime.clientNodeStatusProblem('access', undefined);
          } catch (cause) {return resultProblem(cause, 'observation');}
        },
        () => {
          try {return journal.facts.read(readOriginal);}
          catch (cause) {return resultProblem(cause, 'journal');}
        },
        async (snapshot, at) => {
          try {
            const saved = originals.get(snapshot);
            if (saved === undefined) throw fail('RunStateObservationUnavailable');
            const observation = await observe(saved, restoreUnpublished(saved), at);
            if ('issue' in observation) return observation.withCurrent(() => {
              throw fail(observation.issue === 'unavailable' ? 'ClientOperationUnavailable' : 'RunStateObservationUnavailable');
            });
            return runtime.clientNodeStatusObservation(observation.wire, observation.manifest, observation);
          } catch (cause) {return resultProblem(cause, 'observation');}
        },
        evidence => {
          try {
            return evidence.withCurrent(() => {
              assertCurrent();
              return runtime.clientNodeStatusUnit();
            });
          } catch (cause) {return resultProblem(cause, 'observation');}
        },
        async () => {
          try {
            await release();
            return runtime.clientNodeStatusUnit();
          } catch (cause) {return runtime.clientNodeStatusProblem('observation', cause);}
        },
        (plan, evidence) => {
          let staged = false;
          let rolledBack = false;
          try {
            const {stamp} = journal.facts.write(rows => evidence.withCurrent(() => {
              assertCurrent();
              stageSdkDeliveryStoragePlan(rows, (guard, mutation) => runtime.clientNodeStatusStage(plan, guard, mutation));
              assertCurrent();
              issued = staged = true;
              settle(true);
              return undefined;
            }), () => {
              rolledBack = true;
              issued = false;
              settle(false);
              return undefined;
            });
            return runtime.clientNodeStatusCommit(true, stamp, undefined, undefined);
          } catch (primary) {
            if (staged && !rolledBack) return runtime.clientNodeStatusCommit(false, undefined, {primary}, primary);
            return resultProblem(primary, 'journal');
          }
        },
        ({primary}, confirm) => {
          let confirmed: RuntimeObject | undefined;
          try {
            const recovered = journal.facts.recoverConfirmedWrite(primary, rows => {
              const original = checked(readOriginal(rows, undefined)) as RuntimeObject;
              if (!confirm(original)) return false;
              confirmed = original;
              return true;
            });
            return runtime.clientNodeStatusOpenAttempt(recovered ? confirmed : undefined);
          } catch (cause) {return resultProblem(cause, 'journal');}
        },
        monotonic => runtime.clientNodeStatusClock(monotonic ? process.hrtime.bigint() / 1_000_000n : BigInt(Date.now())),
        fund.state,
        readOnly === true,
        (ok, wireOrCode, cause) => Object.freeze({ok, wireOrCode, cause}),
      );
      if (result.ok) return Object.freeze(JSON.parse(result.wireOrCode) as WireRunState);
      if (result.wireOrCode === 'RunStateCancelled') signal?.throwIfAborted();
      if (result.wireOrCode === 'MoonBitHostFailure')
        throw Object.assign(new Error(result.wireOrCode, {cause: result.cause}), {code: result.wireOrCode});
      if (result.cause !== undefined) throw result.cause;
      throw fail(result.wireOrCode);
    }
    const confirm = (plan: RuntimeObject, rows: Rows, read: () => object,
      acknowledged?: DataStamp, observed?: DataStamp) => {
      const wire = checked(runtime.clientConfirmNodeRunStateStorageUpdate(plan, acknowledged, observed, read,
        (namespace, key, low, high, body) =>
          rows.matchExact([{key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body}])));
      if (typeof wire !== 'string') throw fail('RunStateObservationUnavailable');
      assertCurrent();
      return wire;
    };

    if (await authorize() !== true) throw fail('RunStateAccessDenied');
    const before = journal.facts.read((rows, mark) => withRead(rows, read => {
      const saved = read();
      if (!saved.supported) throw fail('ClientOperationUnavailable');
      const retained = settled === undefined ? restoreUnpublished(saved.original) : undefined;
      return Object.freeze({saved, retained, mark});
    }));
    const observation = await observe(before.saved.original, before.retained);
    if (await authorize() !== true) throw fail('RunStateAccessDenied');
    assertCurrent();
    if ('issue' in observation) return observation.withCurrent(() => {
      throw fail(observation.issue === 'unavailable' ? 'ClientOperationUnavailable' : 'RunStateObservationUnavailable');
    });
    const {wire, manifest} = observation;

    const selected = journal.facts.read((rows, mark) => withRead(rows, read => {
      const physicalRead = bindDeliveryStorageRead(rows, fund.body);
      const claim = settled === undefined ? undefined : borrowNodeValuesSettledStop(settled, ref);
      const plan = runtimeUnboxedReferenceOption(checked(runtime.clientPrepareNodeRunStateStorageUpdate(
        before.saved.snapshot, before.mark, mark, () => read().snapshot, manifest, wire, fund.state, claim,
        (namespace, key, low, high, present, missing) => {
          const original = physicalRead(namespace, key, [low, high]);
          return original === undefined ? missing : present(original.key, ...original.revision, original.body);
        }, fund.run, fund.encode)));
      if (plan === undefined) throw fail('RunStateObservationChanged');
      const update = runtimeField(plan, 0);
      const retainedWire = runtimeUnboxedReferenceOption(runtimeField(plan, 1));
      if (update === null || typeof update !== 'object' || Reflect.has(update, 'then') ||
          (retainedWire !== undefined && typeof retainedWire !== 'string')) {
        throw fail('RunStateObservationUnavailable');
      }
      const original = update as RuntimeObject;
      return retainedWire === undefined ? Object.freeze({kind: 'staged' as const, original}) :
        observation.withCurrent(() => {
          assertCurrent();
          return Object.freeze({kind: 'retained' as const, wire: retainedWire});
        });
    }));
    if (selected.kind === 'retained') {
      assertCurrent();
      return Object.freeze(JSON.parse(selected.wire) as WireRunState);
    }
    if (readOnly === true) throw fail('RunStateObservationChanged');
    const {original} = selected;
    const confirmRows = (rows: Rows, acknowledged?: DataStamp, mark?: DataStamp) =>
      withRead(rows, read => observation.withCurrent(() =>
        confirm(original, rows, () => read().snapshot, acknowledged, mark)));
    let staged = false;
    let rolledBack = false;
    let acknowledged: DataStamp;
    try {
      ({stamp: acknowledged} = journal.facts.write(rows => observation.withCurrent(() => {
        assertCurrent();
        stageSdkDeliveryStoragePlan(rows, (guard, mutation) =>
          runtime.clientVisitNodeRunStateStorageUpdate(original, guard, mutation));
        assertCurrent();
        staged = true;
        return undefined;
      }), () => {
        rolledBack = true;
        return undefined;
      }));
    } catch (primary) {
      if (staged && !rolledBack) {
        try {
          let settled: string | undefined;
          if (journal.facts.recoverConfirmedWrite(primary, rows => {
            settled = confirmRows(rows);
            return true;
          }) && settled !== undefined) {
            assertCurrent();
            return Object.freeze(JSON.parse(settled) as WireRunState);
          }
        } catch {
          // Preserve the original unknown if same-store reconciliation fails.
        }
      }
      throw primary;
    }
    const observed = journal.facts.read((rows, mark) => confirmRows(rows, acknowledged, mark));
    assertCurrent();
    return Object.freeze(JSON.parse(observed) as WireRunState);
  };
}
