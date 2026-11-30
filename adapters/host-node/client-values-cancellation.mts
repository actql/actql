import {runtimeField, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, encodeJournalWord64, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindNodeValuesSavedRead} from './client-values-saved-original.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {WireCancellationAttempt, WireCancellationLookup, WireRunRef} from '../../packages/client-wire/index.js';

type SavedRead = ReturnType<typeof bindNodeValuesSavedRead>;
type Rows = Parameters<SavedRead>[1];
type Funding = Parameters<SavedRead>[3] & Readonly<{
  encode(bytes: number, nodes: number, depth: number): boolean;
}>;
type Lookup = WireRunRef & Readonly<{cancelId: string; expectedRevision: number}>;
type ReadRows = (namespace: string, key: string, low: number, high: number,
  found: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  absent: SynchronousRuntimeData) => SynchronousRuntimeData;
type StorageVisit = Parameters<Parameters<typeof stageSdkDeliveryStoragePlan>[1]>;
type Publication = Readonly<{
  terminal: boolean;
  withCurrent<Value extends SynchronousRuntimeData>(use: () => Value): Value;
}>;
type Runtime = Readonly<{
  clientPrepareNodeValuesCancellation(saved: object, namespace: string, id: string, revision: number,
    attemptId: string, maxRecords: number, terminal: boolean, point: ReadRows, scan: ReadRows,
    decode: Funding['run'], encode: Funding['encode'], current: () => boolean): unknown;
  clientVisitNodeValuesCancellationStorage(plan: object,
    ...visit: StorageVisit): boolean;
  clientConfirmNodeValuesCancellation(plan: object, exact: StorageVisit[0], current: () => boolean): boolean;
  clientObserveNodeValuesCancellation(saved: object, namespace: string, id: string,
    revision: number, maxRecords: number, point: ReadRows, scan: ReadRows, decode: Funding['run'], current: () => boolean): unknown;
}>;

const unavailable = () => Object.assign(new Error('ClientCancellationUnavailable'), {code: 'ClientCancellationUnavailable'});

function physicalReads(rows: Rows, fund: Funding): readonly [ReadRows, ReadRows] {
  const read = bindDeliveryStorageRead(rows, fund.body);
  return [(namespace, key, low, high, found, absent) => {
    const row = read(namespace, key, [low, high]);
    return row === undefined ? absent : found(row.key, ...row.revision, row.body);
  }, (namespace, key, low, high, found, absent) => {
    const target = {kind: 'after' as const, key: {namespace, key}};
    const header = rows.observe(target);
    if (header === undefined) return absent;
    if (header.bodyBytes > journalNonnegativeI64([low, high]) ||
        fund.body(encodeJournalWord64(header.bodyBytes, 'i64')) !== true) throw unavailable();
    return found(header.key, ...encodeJournalWord64(header.revision, 'i64'), rows.copyExact(target, header));
  }];
}

export function installNodeValuesCancellation(moon: unknown, journal: NodeValuesJournal) {
  const runtime = moon as Runtime;
  const readSaved = bindNodeValuesSavedRead(moon);
  const {maxRecords} = journal.submissionLimits;
  function selected<Value extends SynchronousRuntimeData>(rows: Rows, target: Lookup, fund: Funding,
    current: () => boolean, use: (saved: object, reads: readonly [ReadRows, ReadRows]) => Value): Value {
    if (current() !== true || !Number.isInteger(target.expectedRevision) ||
        target.expectedRevision < 0 || target.expectedRevision > 2147483647) throw unavailable();
    return journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined) throw unavailable();
      return use(readSaved(target, rows, current, fund, policy).original, physicalReads(rows, fund));
    });
  }
  function observe(rows: Rows, target: Lookup, fund: Funding, current: () => boolean) {
    return selected(rows, target, fund, current, (saved, reads) => {
      const wire = runtimeUnboxedReferenceOption(checked(runtime.clientObserveNodeValuesCancellation(saved,
        target.namespaceId, target.cancelId, target.expectedRevision, maxRecords, ...reads, fund.run, current)));
      if (wire !== undefined && typeof wire !== 'string') throw unavailable();
      return wire;
    });
  }
  return Object.freeze({
    cancel(target: Lookup, attemptId: string, fund: Funding, current: () => boolean,
      publication: Publication, stop: () => void): WireCancellationAttempt {
      let original: Readonly<{plan: object; stop: boolean}> | undefined;
      let rolledBack = false;
      let wire: string;
      try {
        ({result: wire} = journal.facts.write(rows => publication.withCurrent(() =>
          selected(rows, target, fund, current, (saved, reads) => {
            const reply = checked(runtime.clientPrepareNodeValuesCancellation(saved, target.namespaceId, target.cancelId,
              target.expectedRevision, attemptId, maxRecords, publication.terminal, ...reads, fund.run, fund.encode, current));
            const wire = runtimeField(reply, 0);
            const plan = runtimeUnboxedReferenceOption(runtimeField(reply, 1));
            const stop = runtimeField(reply, 2);
            if (typeof wire !== 'string' || typeof stop !== 'boolean') throw unavailable();
            if (plan !== undefined) {
              if (plan === null || typeof plan !== 'object' || Reflect.has(plan, 'then')) throw unavailable();
              stageSdkDeliveryStoragePlan(rows, (guard, mutation) =>
                runtime.clientVisitNodeValuesCancellationStorage(plan, guard, mutation));
              original = Object.freeze({plan, stop});
            }
            if (current() !== true) throw unavailable();
            return wire;
          })), () => {rolledBack = true; return undefined;}));
      } catch (primary) {
        if (!rolledBack && original !== undefined) {
          try {
            const pending = original;
            const confirmed = journal.facts.recoverConfirmedWrite(primary, rows =>
              runtime.clientConfirmNodeValuesCancellation(pending.plan, (namespace, key, low, high, body) =>
                rows.matchExact([{key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body}]), current));
            if (confirmed && pending.stop) stop();
          } catch { /* The existing public attempt retains the original unknown reply. */ }
        }
        throw primary;
      }
      if (original?.stop) stop();
      return JSON.parse(wire) as WireCancellationAttempt;
    },
    lookup(target: Lookup, fund: Funding, current: () => boolean): WireCancellationLookup {
      const wire = journal.facts.read(rows => observe(rows, target, fund, current));
      return wire === undefined ? Object.freeze({kind: 'unknown', cancelRef: target}) : JSON.parse(wire) as WireCancellationLookup;
    },
  });
}
