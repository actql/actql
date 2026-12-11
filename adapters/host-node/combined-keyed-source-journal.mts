import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {NodeKeyedRunJournalWrite} from '../host-common/runtime-core.mjs';
import {fail} from './client-request-journal-sql.mjs';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type KeyedRunDefinition = Readonly<{identity: string; wire: string}>;
type KeyedLookupSelection = Readonly<{
  identity: unknown; preparedEffect: unknown; compilation: unknown; compiled: unknown;
  runDefinition: KeyedRunDefinition; graph: unknown; limits: unknown; sourceOriginal?: unknown;
}>;
type KeyedLookupCoordinates = Readonly<{wire: string; batchCid: string; slotCid: string; batchIndex: number}>;
type KeyedActivationRecord = KeyedLookupCoordinates & Readonly<{batchCount: number}>;
type KeyedPageRecord = KeyedLookupCoordinates & Readonly<{activationCid: string}>;
type KeyedActivationSelection = KeyedLookupSelection & Readonly<{activation: unknown}>;
type KeyedPageSelection = KeyedLookupSelection & Readonly<{
  page: unknown; keyedRequest: unknown; activationRecord: KeyedActivationRecord;
}>;
type KeyedRequestControl = Readonly<{
  clientRequestAdmitRecord(scope: string, requestId: string, program: string,
    parameters: string, input: string, logicalScope: string, intent: string): unknown;
  clientRequestRelation(original: unknown, retained: unknown): number;
}>;
type KeyedLookupBinding = [identity: unknown, compiled: unknown, runDefinition: KeyedRunDefinition, graph: unknown];
type KeyedLookupChecks = Readonly<{
  checkClientCompiledEffectRunOwner(compiled: unknown, preparedEffect: unknown, compilation: unknown): SynchronousRuntimeData;
  checkClientCompiledRunDefinition(compiled: unknown, definition: KeyedRunDefinition): SynchronousRuntimeData;
}>;
type KeyedActivationControl = KeyedLookupChecks & Readonly<{
  keyedLookupActivationJournalRecord(activation: unknown,
    ...binding: [...KeyedLookupBinding, limits: unknown, sourceOriginal: unknown]): KeyedActivationRecord | undefined;
  keyedLookupActivationJournalCurrent(activation: unknown,
    ...binding: [...KeyedLookupBinding, sourceOriginal: unknown]): unknown;
}>;
type KeyedPageControl = KeyedLookupChecks & Readonly<{
  keyedLookupPageJournalRecord(page: unknown, keyedRequest: unknown,
    ...binding: [...KeyedLookupBinding, limits: unknown, sourceOriginal: unknown]): KeyedPageRecord | undefined;
  keyedLookupPageJournalCurrent(page: unknown, keyedRequest: unknown,
    ...binding: [...KeyedLookupBinding, sourceOriginal: unknown]): unknown;
}>;

export type KeyedSourceJournal = Readonly<{
  persistOriginalKeyedLookupActivation(ref: WireRunRef, selection: KeyedActivationSelection,
    request: KeyedRequestControl, control: KeyedActivationControl): KeyedActivationRecord;
  persistOriginalKeyedLookupPage(ref: WireRunRef, selection: KeyedPageSelection,
    request: KeyedRequestControl, control: KeyedPageControl): KeyedPageRecord;
}>;

type Usage = Readonly<{bytes: bigint; objects: bigint}>;
type ActivationControl = KeyedActivationControl & Readonly<{
  prepareKeyedRunJournalActivation(original: unknown, compiled: unknown, limits: unknown):
    NodeKeyedRunJournalWrite & Omit<KeyedActivationRecord, 'wire'>;
}>;
type PageControl = KeyedPageControl & Readonly<{
  prepareKeyedRunJournalPage(page: unknown, request: unknown, identity: unknown, compiled: unknown,
    definition: unknown, activation: object, limits: unknown): NodeKeyedRunJournalWrite & Omit<KeyedPageRecord, 'wire'>;
}>;
type Runtime = Readonly<{
  clientNodeCheckKeyedRunJournalWrite(plan: object, runBody: Uint8Array, bytes: bigint, objects: bigint,
    otherObjects: bigint, maxBytes: bigint): Usage | undefined;
}>;
const empty = Object.freeze({bytes: 0n, objects: 0n});

type WriteRows = Parameters<Parameters<ScopedFacts['write']>[0]>[0];
type Journal = Readonly<{write(body: (rows: WriteRows) => undefined): void}>;

export function bindCombinedKeyedSourceJournal(journal: Journal, moon: unknown, maxBytes: bigint): KeyedSourceJournal {
  const runtime = moon as Runtime;
  const record = (write: NodeKeyedRunJournalWrite) => {
    journal.write(rows => {
      const target = {kind: 'key' as const, key: write.run};
      const header = rows.observe(target);
      if (header === undefined || header.bodyBytes > BigInt(write.maxRunBytes)) fail('ClientRunPhysicalStartDenied');
      if (write.original !== undefined && !rows.matchExact([write.original])) fail('ClientKeyedLookupPageUnresolved');
      const prior = rows.reservation(write.usage);
      const next = runtime.clientNodeCheckKeyedRunJournalWrite(write.plan, rows.copyExact(target, header),
        (prior ?? empty).bytes, (prior ?? empty).objects, rows.reservation(write.other)?.objects ?? 0n, maxBytes);
      if (next === undefined) fail('ClientKeyedLookupActivationUnresolved');
      const namespace = rows.namespaceUsage(write.usage.namespace);
      const change = {reservations: (namespace?.reservations ?? 0n) + (prior === undefined ? 1n : 0n),
        bytes: (namespace?.bytes ?? 0n) + next.bytes - (prior?.bytes ?? 0n),
        objects: (namespace?.objects ?? 0n) + next.objects - (prior?.objects ?? 0n)};
      if (prior === undefined) {
        const total = rows.storeUsage(1n);
        if (total === undefined || total.reservations >= BigInt(localSqliteFormat.ordinaryReservationLimit)) {
          fail('ClientKeyedLookupActivationUnresolved');
        }
        rows.insertReservation(write.usage, next);
        rows.replaceStoreUsage(1n, total, {...total, reservations: total.reservations + 1n});
      } else {
        rows.replaceReservation(write.usage, prior, next);
      }
      if (namespace === undefined) rows.insertNamespaceUsage(write.usage.namespace, change);
      else rows.replaceNamespaceUsage(write.usage.namespace, namespace, change);
      rows.insert(write.target, write.body);
      return undefined;
    });
  };
  return Object.freeze({
    persistOriginalKeyedLookupActivation(_ref, facts, _request, publication) {
      const {activation, identity, compiled, preparedEffect, compilation, runDefinition, graph, limits, sourceOriginal} = facts;
      const control = publication as ActivationControl;
      control.checkClientCompiledEffectRunOwner(compiled, preparedEffect, compilation);
      if (control.keyedLookupActivationJournalCurrent(activation, identity, compiled, runDefinition, graph, sourceOriginal) !== true) {
        fail('ForeignClientKeyedLookupOriginal');
      }
      const selected = control.prepareKeyedRunJournalActivation(activation, compiled, limits);
      record(selected);
      return selected;
    },
    persistOriginalKeyedLookupPage(_ref, facts, _request, publication) {
      const {page, keyedRequest, identity, compiled, preparedEffect, compilation, runDefinition,
        graph, limits, sourceOriginal, activationRecord} = facts;
      const control = publication as PageControl;
      control.checkClientCompiledEffectRunOwner(compiled, preparedEffect, compilation);
      if (!('plan' in activationRecord) || control.keyedLookupPageJournalCurrent(page, keyedRequest,
        identity, compiled, runDefinition, graph, sourceOriginal) !== true) fail('ForeignClientKeyedLookupPage');
      const selected = control.prepareKeyedRunJournalPage(page, keyedRequest, identity, compiled,
        runDefinition, activationRecord.plan as object, limits);
      record(selected);
      return selected;
    },
  });
}
