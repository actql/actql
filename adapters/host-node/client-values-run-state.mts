import {runtimeField, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindNodeValuesSavedRead} from './client-values-saved-original.mjs';
import {borrowNodeValuesSettledStop, type NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type ReadSaved = ReturnType<typeof bindNodeValuesSavedRead>;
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
}>;
type RunStateObservation = Readonly<{
  wire: string;
  manifest?: object;
  withCurrent<Value extends SynchronousRuntimeData>(use: () => Value): Value;
}>;
type Operation = Readonly<{
  ref: WireRunRef;
  authorize(): boolean | PromiseLike<boolean>;
  current(): boolean;
  observe(saved: object): RunStateObservation | PromiseLike<RunStateObservation>;
  fund: Funding;
  settled?: NodeValuesSettledStop;
  readOnly?: true;
}>;

const fail = (code: string) => Object.assign(new Error(code), {code});

// This adapter only stages state already observed by the original authorized
// Publisher or unpublished execution owner. Common compares the originals and
// decides the public revision. A throwing Write can only be observed in Read.
export function bindNodeValuesRunState(moon: unknown,
  journal: Pick<NodeValuesJournal, 'facts' | 'withPublisherInstallation'>) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientPrepareNodeRunStateStorageUpdate !== 'function' ||
      typeof runtime.clientVisitNodeRunStateStorageUpdate !== 'function' ||
      typeof runtime.clientConfirmNodeRunStateStorageUpdate !== 'function') {
    throw fail('RunStateObservationUnavailable');
  }
  const readSaved = bindNodeValuesSavedRead(moon);
  return async ({ref: originalRef, current, authorize, observe, fund, settled, readOnly}: Operation): Promise<WireRunState> => {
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
    const before = journal.facts.read((rows, mark) =>
      withRead(rows, read => Object.freeze({saved: read(), mark})));
    const observation = await observe(before.saved.original);
    const {wire, manifest} = observation;
    if (await authorize() !== true) throw fail('RunStateAccessDenied');
    assertCurrent();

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
