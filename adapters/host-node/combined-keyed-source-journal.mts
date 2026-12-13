import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.d.ts';
import type {NodeKeyedRunJournalWrite} from '../host-common/runtime-core.mjs';
import {fail} from './client-request-journal-sql.mjs';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type Usage = Readonly<{bytes: bigint; objects: bigint}>;
type Definition = Readonly<{identity: string; wire: string}>;
type Selection = Readonly<{
  identity: unknown; preparedEffect: unknown; compilation: unknown; compiled: unknown;
  runDefinition: Definition; graph: unknown; limits: unknown; sourceOriginal?: unknown;
}>;
type Coordinates = Readonly<{wire: string; batchCid: string; slotCid: string; batchIndex: number}>;
type ActivationRecord = Coordinates & Readonly<{batchCount: number; plan?: object}>;
type PageRecord = Coordinates & Readonly<{activationCid: string}>;
type OriginalBinding = [identity: unknown, compiled: unknown, definition: Definition, graph: unknown, sourceOriginal: unknown];
type Control = Readonly<{
  checkClientCompiledEffectRunOwner(compiled: unknown, preparedEffect: unknown, compilation: unknown): SynchronousRuntimeData;
}>;
type ActivationControl = Control & Readonly<{
  keyedLookupActivationJournalCurrent(activation: unknown, ...binding: OriginalBinding): unknown;
  prepareKeyedRunJournalActivation(original: unknown, compiled: unknown, limits: unknown):
    NodeKeyedRunJournalWrite & Omit<ActivationRecord, 'wire'>;
}>;
type PageControl = Control & Readonly<{
  keyedLookupPageJournalCurrent(page: unknown, keyedRequest: unknown, ...binding: OriginalBinding): unknown;
  prepareKeyedRunJournalPage(page: unknown, request: unknown, identity: unknown, compiled: unknown,
    definition: unknown, activation: object, limits: unknown): NodeKeyedRunJournalWrite & Omit<PageRecord, 'wire'>;
}>;
export type CombinedKeyedSourceJournal = Readonly<{
  persistOriginalKeyedLookupActivation(ref: WireRunRef, facts: Selection & Readonly<{activation: unknown}>,
    request: unknown, publication: ActivationControl): ActivationRecord;
  persistOriginalKeyedLookupPage(ref: WireRunRef,
    facts: Selection & Readonly<{page: unknown; keyedRequest: unknown; activationRecord: ActivationRecord}>,
    request: unknown, publication: PageControl): PageRecord;
}>;
type Runtime = Readonly<{
  clientNodeCheckKeyedRunJournalWrite(plan: object, runBody: Uint8Array, bytes: bigint, objects: bigint,
    otherObjects: bigint, maxBytes: bigint): Usage | undefined;
}>;
const empty = Object.freeze({bytes: 0n, objects: 0n});

type WriteRows = Parameters<Parameters<ScopedFacts['write']>[0]>[0];
type Journal = Readonly<{write(body: (rows: WriteRows) => undefined): void}>;

export function bindCombinedKeyedSourceJournal(journal: Journal, moon: unknown, maxBytes: bigint): CombinedKeyedSourceJournal {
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
    persistOriginalKeyedLookupActivation(_ref, facts, _request, control) {
      const {activation, identity, compiled, preparedEffect, compilation, runDefinition, graph, limits, sourceOriginal} = facts;
      control.checkClientCompiledEffectRunOwner(compiled, preparedEffect, compilation);
      if (control.keyedLookupActivationJournalCurrent(activation, identity, compiled, runDefinition, graph, sourceOriginal) !== true) {
        fail('ForeignClientKeyedLookupOriginal');
      }
      const selected = control.prepareKeyedRunJournalActivation(activation, compiled, limits);
      record(selected);
      return selected;
    },
    persistOriginalKeyedLookupPage(_ref, facts, _request, control) {
      const {page, keyedRequest, identity, compiled, preparedEffect, compilation, runDefinition,
        graph, limits, sourceOriginal, activationRecord} = facts;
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
