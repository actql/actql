import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {bindDeliveryStorageRead, encodeJournalWord64, journalNonnegativeI64}
  from '../host-common/runtime-result-delivery-control.mjs';
import type {bindLocalSqliteRecordRows} from '../store-local/local-sqlite-record-rows.mjs';

type Word64 = ReturnType<typeof encodeJournalWord64>;
type Rows = ReturnType<typeof bindLocalSqliteRecordRows>;
type WriteRows = Pick<Rows, 'observe' | 'copyExact' | 'matchExact' | 'readPublicationEvidenceUsage' |
  'reservation' | 'namespaceUsage' | 'storeUsage' | 'insertReservation' | 'insertNamespaceUsage' |
  'replaceNamespaceUsage' | 'replaceStoreUsage' | 'insert' | 'compareExchange'>;
type CapacityWords = Readonly<{bytes: Word64; objects: Word64; reservations: Word64; storeReservations: Word64}>;
type Capacity = Readonly<{namespace: string; key: string; bytes: Word64; objects: Word64; insert: boolean}>;
type Mutation = Readonly<{namespace: string; key: string; expected: Word64 | undefined; body: Uint8Array}>;

function fail(): never {
  throw Object.assign(new Error('ClientNodeDeliveryStorageOriginalChanged'), {code: 'ClientNodeDeliveryStorageOriginalChanged'});
}

// The caller supplies the rows loan of the same Publication Write that
// selected the original index and evidence. All bounds and successors come
// from Common. This adapter keeps BigInt values through the SQLite calls.
export function bindNodeValuesDeliveryWrite(rows: WriteRows, fundBody: Parameters<typeof bindDeliveryStorageRead>[1]) {
  let observedScope: string | undefined;
  let reservationStarted = false;
  let reserved = false;
  let mutationEntered = false;

  const current = (): undefined => {
    if (!rows.matchExact([])) return fail();
    return undefined;
  };
  const read = bindDeliveryStorageRead(rows, fundBody);
  function observeEvidenceUsage(scope: string, maximumRows: Word64, maximumBodyBytes: Word64) {
    if (observedScope !== undefined) return fail();
    const {rows: records, bodyBytes} = rows.readPublicationEvidenceUsage(scope, {
      rows: journalNonnegativeI64(maximumRows), bodyBytes: journalNonnegativeI64(maximumBodyBytes),
    });
    observedScope = scope;
    return {rows: encodeJournalWord64(records, 'i64'), bodyBytes: encodeJournalWord64(bodyBytes, 'i64')};
  }
  function reserveEvidenceScope(
    selection: Capacity, selectSuccessor: (observed: CapacityWords) => CapacityWords | undefined,
  ): undefined {
    current();
    if (selection.key !== observedScope || reservationStarted) return fail();
    reservationStarted = true;
    const {namespace, key} = selection;
    const amount = {bytes: journalNonnegativeI64(selection.bytes), objects: journalNonnegativeI64(selection.objects)};
    const prior = rows.reservation({namespace, key});
    if (!selection.insert) {
      if (prior === undefined || prior.bytes !== amount.bytes || prior.objects !== amount.objects) return fail();
    } else {
      if (prior !== undefined) return fail();
      const usage = rows.namespaceUsage(namespace);
      const total = rows.storeUsage(1n);
      if (total?.records !== null || total.payloadBytes !== null) return fail();
      const successor = selectSuccessor({
        bytes: encodeJournalWord64(usage?.bytes ?? 0n, 'i64'),
        objects: encodeJournalWord64(usage?.objects ?? 0n, 'i64'),
        reservations: encodeJournalWord64(usage?.reservations ?? 0n, 'i64'),
        storeReservations: encodeJournalWord64(total.reservations, 'i64'),
      });
      if (successor === undefined) return fail();
      const next = {bytes: journalNonnegativeI64(successor.bytes), objects: journalNonnegativeI64(successor.objects),
        reservations: journalNonnegativeI64(successor.reservations)};
      const nextTotal = {...total, reservations: journalNonnegativeI64(successor.storeReservations)};
      rows.insertReservation({namespace, key}, amount);
      if (usage === undefined) rows.insertNamespaceUsage(namespace, next);
      else rows.replaceNamespaceUsage(namespace, usage, next);
      rows.replaceStoreUsage(1n, total, nextTotal);
    }
    reserved = true;
    return undefined;
  }
  function stageMutations(mutations: readonly Mutation[]): Word64[] {
    current();
    if (!reserved || mutationEntered) return fail();
    mutationEntered = true;
    return mutations.map(({namespace, key, expected, body}) => {
      const revision = expected === undefined
        ? rows.insert({namespace, key}, body)
        : rows.compareExchange({namespace, key}, journalNonnegativeI64(expected), body);
      return encodeJournalWord64(revision, 'i64');
    });
  }
  return Object.freeze({current, read, observeEvidenceUsage, reserveEvidenceScope, stageMutations});
}

type NodeDeliveryOperation = Readonly<{
  clock: object; requestedAt: string; resultName: string; format: string; principal: string; purpose: string;
  attemptId: string; maxBytes: number; maxResults: number;
}>;
type OriginalDeliveryPreparation = object & Readonly<{then?: never}>;
type OfferDeliveryRows = (visit: (namespace: string, key: string, compare: boolean, low: number,
  high: number, body: Uint8Array) => boolean) => boolean;
type Runtime = Readonly<{
  clientStageNodeValuesSdkFirstDelivery(saved: object, account: unknown, owner: object, view: object,
    clock: object, requestedAt: string, resultName: string, format: string, principal: string,
    purpose: string, attemptId: string, maxBytes: number, maxResults: number, maxReservations: number,
    read: (namespace: string, key: string, low: number, high: number,
      present: (key: string, low: number, high: number, body: Uint8Array) => unknown, missing: unknown) => unknown,
    observeUsage: (scope: string, limits: readonly number[], accept: (words: readonly number[]) => unknown) => unknown,
    reserve: (namespace: string, key: string, amount: readonly number[], insert: boolean,
      selectSuccessor: (words: readonly number[]) => readonly number[]) => boolean,
    apply: (offer: OfferDeliveryRows) => readonly number[],
    current: () => boolean): unknown;
  clientAcknowledgeNodeValuesSdkFirstDelivery(original: OriginalDeliveryPreparation, confirmed: boolean): boolean;
}>;

function deliveryWords(words: readonly number[], offset: number, extent: number): Word64 {
  if (words.length !== extent) return fail();
  return [words[offset], words[offset + 1]];
}

export function bindNodeValuesDeliveryRuntime(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientStageNodeValuesSdkFirstDelivery !== 'function' ||
      typeof runtime.clientAcknowledgeNodeValuesSdkFirstDelivery !== 'function') fail();
  return Object.freeze({
    stage(logical: Readonly<{saved: object; account: unknown; owner: object; view: object}>,
      operation: NodeDeliveryOperation, rows: WriteRows, fundBody: Parameters<typeof bindDeliveryStorageRead>[1],
      current: () => boolean): OriginalDeliveryPreparation {
      const port = bindNodeValuesDeliveryWrite(rows, fundBody);
      const {saved, account, owner, view} = logical;
      const {clock, requestedAt, resultName, format, principal, purpose, attemptId, maxBytes, maxResults} = operation;
      const staged = checked(runtime.clientStageNodeValuesSdkFirstDelivery(saved, account, owner, view,
        clock, requestedAt, resultName, format, principal, purpose, attemptId, maxBytes, maxResults,
        localSqliteFormat.ordinaryReservationLimit,
        (namespace, key, low, high, present, missing) => {
          const row = port.read(namespace, key, [low, high]);
          return row === undefined ? missing : present(row.key, ...row.revision, row.body);
        },
        (scope, limits, accept) => {
          const observed = port.observeEvidenceUsage(scope, deliveryWords(limits, 0, 4), deliveryWords(limits, 2, 4));
          return accept([...observed.rows, ...observed.bodyBytes]);
        },
        (namespace, key, amount, insert, selectSuccessor) => {
          port.reserveEvidenceScope({namespace, key, insert,
            bytes: deliveryWords(amount, 0, 4), objects: deliveryWords(amount, 2, 4)}, prior => {
            const next = selectSuccessor([...prior.bytes, ...prior.objects, ...prior.reservations, ...prior.storeReservations]);
            if (next.length === 0) return undefined;
            return {bytes: deliveryWords(next, 0, 8), objects: deliveryWords(next, 2, 8),
              reservations: deliveryWords(next, 4, 8), storeReservations: deliveryWords(next, 6, 8)};
          });
          return true;
        },
        offer => {
          const mutations: Mutation[] = [];
          if (!offer((namespace, key, compare, low, high, body) => {
            mutations.push({namespace, key, expected: compare ? [low, high] : undefined, body});
            return true;
          })) return fail();
          return port.stageMutations(mutations).flat();
        },
        current));
      const result = runtimeUnboxedReferenceOption(staged);
      if (result === undefined) {
        throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
      }
      if (typeof result !== 'object' || result === null || Reflect.has(result, 'then')) return fail();
      return result as OriginalDeliveryPreparation;
    },
    acknowledge(original: OriginalDeliveryPreparation, confirmed: boolean): undefined {
      if (runtime.clientAcknowledgeNodeValuesSdkFirstDelivery(original, confirmed) !== true) return fail();
      return undefined;
    },
  });
}
