import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, encodeJournalWord64, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import {createInferEntryPersistenceGate} from './infer-entry-persistence.mjs';

type Facts = NodeValuesJournal['facts'];
type ReadRows = Parameters<Parameters<Facts['read']>[0]>[0];
type WriteRows = Parameters<Parameters<Facts['write']>[0]>[0];
type ReadBody = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  absent: SynchronousRuntimeData) => SynchronousRuntimeData;
type FundDecode = (stage: string, bytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type FundBody = Parameters<typeof bindDeliveryStorageRead>[1];
type Visit = Parameters<typeof stageSdkDeliveryStoragePlan>[1];
type Opaque = object & Readonly<{then?: never}>;
type Reservation = Readonly<{target: Readonly<{namespace: string; key: string}>;
  selected: Readonly<{bytes: bigint; objects: bigint}>}>;
type Run = Readonly<{
  compiled: object; request: object; definition: object;
  current(): boolean;
  fundBody: FundBody;
  fundRun: FundDecode;
  fundEntry(bytes: number): boolean;
  maxScopeBytes: bigint;
}>;
type Reserve = (namespace: string, key: string,
  successor: (exists: boolean, observed: number[]) => readonly number[]) => boolean;
type Runtime = Readonly<{
  clientProgramPrepareInferEntryJournalWrite(entry: object, prepared: object, compiled: object,
    request: object, definition: object, read: ReadBody, absent: (namespace: string, key: string) => boolean,
    fundRun: FundDecode, fundEntry: Run['fundEntry']): unknown;
  clientProgramVisitInferEntryJournalWrite(plan: Opaque, limits: readonly number[],
    guard: Parameters<Visit>[0], reserve: Reserve, mutation: Parameters<Visit>[1]): boolean;
  clientProgramObserveInferEntryJournalWrite(plan: Opaque, prepared: object, read: ReadBody): unknown;
  clientProgramPrepareInferSettlementJournalWrite(active: object, prepared: object, entry: Opaque,
    request: object, publisher: object, read: ReadBody, absent: (namespace: string, key: string) => boolean,
    fundRun: FundDecode, fundIndex: (bytes: number) => boolean): unknown;
  clientProgramVisitInferSettlementJournalWrite(plan: Opaque, limits: readonly number[],
    guard: Parameters<Visit>[0], reserve: Reserve, mutation: Parameters<Visit>[1]): boolean;
  clientProgramObserveInferSettlementJournalWrite(plan: Opaque, read: ReadBody): unknown;
}>;
type PrepareWrite = (read: ReadBody, absent: (namespace: string, key: string) => boolean) => unknown;
type VisitWrite = (plan: Opaque, limits: readonly number[],
  guard: Parameters<Visit>[0], reserve: Reserve, mutation: Parameters<Visit>[1]) => boolean;
type ObserveWrite = (plan: Opaque, read: ReadBody) => unknown;

const unavailable = () => new Error('ModelCallEntryJournalOriginalUnavailable');

function modelEntryPhysicalRead(rows: ReadRows, fundBody: FundBody): ReadBody {
  const read = bindDeliveryStorageRead(rows, fundBody);
  return (namespace, key, low, high, present, absent) => {
    const original = read(namespace, key, [low, high]);
    return original === undefined ? absent : present(original.key, ...original.revision, original.body);
  };
}

function reserveScope(rows: WriteRows, namespace: string, key: string,
  successor: Parameters<Reserve>[2]): Reservation | undefined {
  const target = {namespace, key};
  const prior = rows.reservation(target);
  const usage = rows.namespaceUsage(namespace);
  const store = rows.storeUsage(1n);
  if (store?.records !== null || store.payloadBytes !== null) return undefined;
  const observed = [prior?.bytes ?? 0n, prior?.objects ?? 0n, usage?.reservations ?? 0n,
    usage?.bytes ?? 0n, usage?.objects ?? 0n, store.reservations]
    .flatMap(value => encodeJournalWord64(value, 'i64'));
  const changed = successor(prior !== undefined, observed);
  if (changed.length !== 12) return undefined;
  const word = (offset: number) => journalNonnegativeI64([changed[offset], changed[offset + 1]]);
  const selected = {bytes: word(0), objects: word(2)};
  const totals = {reservations: word(4), bytes: word(6), objects: word(8)};
  const count = word(10);
  if (prior === undefined) rows.insertReservation(target, selected);
  else rows.replaceReservation(target, prior, selected);
  if (usage === undefined) rows.insertNamespaceUsage(namespace, totals);
  else rows.replaceNamespaceUsage(namespace, usage, totals);
  if (store.reservations !== count) rows.replaceStoreUsage(1n, store, {...store, reservations: count});
  return {target, selected};
}

// Bind both Entry entrances to the same admitted Run and physical Journal.
// A lost commit response remains Unknown to the one-shot Model send gate.
// Its separate exact Read can restore data custody for this one Store.
export function bindNodeModelEntryJournal(moon: unknown, {facts}: Pick<NodeValuesJournal, 'facts'>, run: Run) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientProgramPrepareInferEntryJournalWrite !== 'function' ||
      typeof runtime.clientProgramVisitInferEntryJournalWrite !== 'function' ||
      typeof runtime.clientProgramObserveInferEntryJournalWrite !== 'function' ||
      typeof run.maxScopeBytes !== 'bigint' || run.maxScopeBytes <= 0n) {
    throw new TypeError('ModelCallEntryJournalUnavailable');
  }
  const maximums = Object.freeze([...encodeJournalWord64(run.maxScopeBytes, 'i64'),
    ...encodeJournalWord64(BigInt(localSqliteFormat.ordinaryReservationLimit), 'i64')]);
  const assertCurrent = (rows: ReadRows) => {
    if (!rows.matchExact([]) || run.current() !== true) throw new Error('ModelCallEntryJournalRunChanged');
  };

  function bindWrite(prepare: PrepareWrite, visit: VisitWrite, observeOriginal: ObserveWrite) {
    type Plan = Readonly<{original: Opaque; reservation: Reservation}>;
    let entered = false;
    let uncertain: Readonly<{plan: Plan; primary: unknown}> | undefined;
    const observe = (rows: ReadRows, {original, reservation}: Plan) => {
      assertCurrent(rows);
      const exact = checked(observeOriginal(original, modelEntryPhysicalRead(rows, run.fundBody))) === true;
      const reserved = exact ? rows.reservation(reservation.target) : undefined;
      assertCurrent(rows);
      return reserved?.bytes === reservation.selected.bytes && reserved.objects === reservation.selected.objects;
    };
    return Object.freeze({
      save(): Opaque {
        if (entered) throw unavailable();
        entered = true;
        let staged: Plan | undefined;
        let rolledBack = false;
        let plan: Plan;
        try {
          ({result: plan} = facts.write(rows => {
            assertCurrent(rows);
            const original = runtimeUnboxedReferenceOption(checked(prepare(
              modelEntryPhysicalRead(rows, run.fundBody),
              (namespace, key) => rows.observe({kind: 'key', key: {namespace, key}}) === undefined)));
            if (typeof original !== 'object' || original === null || Reflect.has(original, 'then')) throw unavailable();
            const selected = original as Opaque;
            let reservation: Reservation | undefined;
            stageSdkDeliveryStoragePlan(rows, (guard, mutation) =>
              visit(selected, maximums, guard, (namespace, key, successor) => {
                assertCurrent(rows);
                reservation = reserveScope(rows, namespace, key, successor);
                return reservation !== undefined;
              }, mutation));
            if (reservation === undefined) throw unavailable();
            assertCurrent(rows);
            return staged = Object.freeze({original: selected, reservation});
          }, () => {
            rolledBack = true;
            return undefined;
          }));
        } catch (primary) {
          if (staged !== undefined && !rolledBack) uncertain = {plan: staged, primary};
          throw primary;
        }
        if (!facts.read(rows => observe(rows, plan))) throw unavailable();
        return plan.original;
      },
      observeCommitted(): boolean {
        if (uncertain === undefined) return false;
        const {plan, primary} = uncertain;
        try {
          if (facts.recoverConfirmedWrite(primary, rows => observe(rows, plan))) {
            uncertain = undefined;
            return true;
          }
        } catch {
          // Preserve the original physical error through a refused Read.
        }
        throw primary;
      },
    });
  }

  return (entry: object, prepared: object) => {
    const entryWrite = bindWrite(
      (read, absent) => runtime.clientProgramPrepareInferEntryJournalWrite(entry, prepared,
        run.compiled, run.request, run.definition, read, absent, run.fundRun, run.fundEntry),
      runtime.clientProgramVisitInferEntryJournalWrite,
      (plan, read) => runtime.clientProgramObserveInferEntryJournalWrite(plan, prepared, read));
    let confirmedEntry: Opaque | undefined;
    let settlementSelected = false;
    return Object.freeze({
      save(): undefined {
        confirmedEntry = entryWrite.save();
        return undefined;
      },
      observeCommitted: entryWrite.observeCommitted,
      settlement(active: object, publisher: object, fundIndex: (bytes: number) => boolean) {
        const originalEntry = confirmedEntry;
        if (settlementSelected || originalEntry === undefined ||
            typeof runtime.clientProgramPrepareInferSettlementJournalWrite !== 'function' ||
            typeof runtime.clientProgramVisitInferSettlementJournalWrite !== 'function' ||
            typeof runtime.clientProgramObserveInferSettlementJournalWrite !== 'function') throw unavailable();
        settlementSelected = true;
        const write = bindWrite(
          (read, absent) => runtime.clientProgramPrepareInferSettlementJournalWrite(active, prepared, originalEntry,
            run.request, publisher, read, absent, run.fundRun, fundIndex),
          runtime.clientProgramVisitInferSettlementJournalWrite,
          runtime.clientProgramObserveInferSettlementJournalWrite);
        return Object.freeze({
          save(): undefined {
            write.save();
            return undefined;
          },
          observeCommitted: write.observeCommitted,
        });
      },
    });
  };
}

// Dispatch and resume call this same bound save. Only the original known
// transaction return and its exact read can reach the Common acknowledgement.
export function bindNodeModelEntryJournalPersistence<View, Observation>(
  moon: Parameters<typeof createInferEntryPersistenceGate<View, Observation>>[0]['moon'],
  journal: Pick<NodeValuesJournal, 'facts'>,
  run: Run,
  preparedCallSet: object,
  ioNotification: Parameters<typeof createInferEntryPersistenceGate<View, Observation>>[0]['ioNotification'],
) {
  const bind = bindNodeModelEntryJournal(moon, journal, run);
  const gate = createInferEntryPersistenceGate({moon, preparedCallSet, ioNotification});
  const entries = new WeakMap<object, ReturnType<typeof bind>>();
  return Object.freeze({
    begin(entry: object) {
      return gate(entry, () => {
        const original = bind(entry, preparedCallSet);
        entries.set(entry, original);
        original.save();
        return original;
      }, () => true);
    },
    observeCommitted(entry: object): boolean {
      return entries.get(entry)?.observeCommitted() ?? false;
    },
    settlement(entry: object, active: object, publisher: object, fundIndex: (bytes: number) => boolean) {
      const original = entries.get(entry);
      if (original === undefined) throw unavailable();
      return original.settlement(active, publisher, fundIndex);
    },
  });
}
