import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, encodeJournalWord64, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {WireCancellationAttempt, WireCancellationLookup, WireRequestCancellation, WireRunRef} from '../../packages/client-wire/index.js';

type SavedRead = ReturnType<typeof bindJournalSavedRunRead>;
type Rows = Parameters<SavedRead>[1];
type WriteRows = Parameters<Parameters<NodeValuesJournal['facts']['write']>[0]>[0];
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
type RequestScope = Pick<WireRunRef, 'namespaceId' | 'authorityScopeCid'>;
type CancelledEffect = Readonly<{run_definition_cid: string; checkpoint_id: string; checkpoint_cid: string;
  scope: Readonly<{namespace_id: string; authority_scope_cid: string; store_binding: string}>}>;
type CancellationStorageVisit = [...StorageVisit, retire: StorageVisit[0]];
type AuthenticateEpoch = (payload: string, tag: Uint8Array) => boolean;
type Runtime = Readonly<{
  clientPrepareNodeRequestCancellation(namespace: string, scope: string, requestId: string, point: ReadRows,
    authenticate: AuthenticateEpoch, terminal: (run: object) => boolean, submission: Funding['submission'],
    decode: Funding['run'], encode: Funding['encode'], current: () => boolean, retained: object,
    at: string, modelStopConfirmed: (runDefinitionCid: string) => boolean): unknown;
  clientVisitNodeRequestCancellationStorage(plan: object, ...visit: CancellationStorageVisit): boolean;
  clientConfirmNodeRequestCancellation(plan: object, namespace: string, scope: string, requestId: string, point: ReadRows,
    authenticate: AuthenticateEpoch, submission: Funding['submission'], encode: Funding['encode'],
    current: () => boolean): boolean;
  clientPrepareNodeValuesCancellation(saved: object, namespace: string, id: string, revision: number,
    attemptId: string, maxRecords: number, terminal: boolean, at: string, modelStopConfirmed: boolean, point: ReadRows, scan: ReadRows,
    decode: Funding['run'], encode: Funding['encode'], current: () => boolean): unknown;
  clientVisitNodeValuesCancellationStorage(plan: object,
    ...visit: CancellationStorageVisit): boolean;
  clientRecoverNodeValuesCancellation(plan: object, exact: StorageVisit[0],
    absent: (namespace: string, key: string) => boolean, current: () => boolean, committed: () => void): boolean;
  clientObserveNodeValuesCancellation(saved: object, namespace: string, id: string,
    revision: number, maxRecords: number, point: ReadRows, scan: ReadRows, decode: Funding['run'], current: () => boolean): unknown;
}>;

const unavailable = () => Object.assign(new Error('ClientCancellationUnavailable'), {code: 'ClientCancellationUnavailable'});

function physicalReads(rows: Rows, fund: Funding): readonly [ReadRows, ReadRows] {
  const read = bindDeliveryStorageRead(rows, words => fund.body(journalNonnegativeI64(words)));
  return [(namespace, key, low, high, found, absent) => {
    const row = read(namespace, key, [low, high]);
    return row === undefined ? absent : found(row.key, ...row.revision, row.body);
  }, (namespace, key, low, high, found, absent) => {
    const target = {kind: 'after' as const, key: {namespace, key}};
    const header = rows.observe(target);
    if (header === undefined) return absent;
    if (header.bodyBytes > journalNonnegativeI64([low, high]) ||
        fund.body(header.bodyBytes) !== true) throw unavailable();
    return found(header.key, ...encodeJournalWord64(header.revision, 'i64'), rows.copyExact(target, header));
  }];
}

function stageCancellationStorage(rows: WriteRows, visit: (...callbacks: CancellationStorageVisit) => boolean) {
  stageSdkDeliveryStoragePlan(rows, (guard, mutation) => visit(guard, mutation, (namespace, key, low, high, body) => {
    rows.removeExact({key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body});
    return true;
  }));
}

export function installNodeValuesCancellation(moon: unknown, journal: NodeValuesJournal) {
  const runtime = moon as Runtime;
  const readSaved = bindJournalSavedRunRead(moon);
  const {maxRecords} = journal.submissionLimits;
  function selected<Value extends SynchronousRuntimeData>(rows: Rows, target: Lookup, fund: Funding,
    current: () => boolean, use: (saved: object, reads: readonly [ReadRows, ReadRows]) => Value): Value {
    if (current() !== true || !Number.isInteger(target.expectedRevision) ||
        target.expectedRevision < 0 || target.expectedRevision > 2147483647) throw unavailable();
    return journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined) throw unavailable();
      const saved = readSaved(target, rows, current, fund, policy);
      return use(saved.original, physicalReads(rows, fund));
    });
  }
  function observe(rows: Rows, target: Lookup, fund: Funding, current: () => boolean) {
    return selected(rows, target, fund, current, (saved, reads) => {
      const observed = runtime.clientObserveNodeValuesCancellation(saved,
        target.namespaceId, target.cancelId, target.expectedRevision, maxRecords, ...reads, fund.run, current);
      if (runtimeIsError(observed)) throw runtimeField(observed, 0);
      const wire = runtimeUnboxedReferenceOption(checked(observed));
      if (wire !== undefined && typeof wire !== 'string') throw unavailable();
      return wire;
    });
  }
  return Object.freeze({
    cancelRequest(scope: RequestScope, requestId: string, fund: Funding, current: () => boolean,
      retained: object, terminal: (run: object, rows: Rows, current: () => boolean) => boolean,
      at: string, modelStopConfirmed: (ref: WireRunRef) => boolean,
      stop: (ref: WireRunRef, closedWaitingCheckpoint: boolean, pendingEffect?: CancelledEffect) => void): WireRequestCancellation {
      const {namespaceId, authorityScopeCid} = scope;
      const runRef = (runDefinitionCid: string): WireRunRef => Object.freeze({namespaceId, authorityScopeCid, runDefinitionCid});
      let staged: Readonly<{plan: object; ref?: WireRunRef; closedWaitingCheckpoint: boolean;
        pendingEffect?: CancelledEffect}> | undefined;
      let rolledBack = false;
      const scoped = (rows: Rows) => () => rows.matchExact([]) && current() === true;
      let response: WireRequestCancellation;
      try {
        ({result: response} = journal.facts.write(rows => {
          const live = scoped(rows);
          if (!live()) throw unavailable();
          return journal.epoch.withOriginal(rows, words => fund.body(journalNonnegativeI64(words)), authority => {
            const [point] = physicalReads(rows, fund);
            const raw = runtime.clientPrepareNodeRequestCancellation(namespaceId, authorityScopeCid, requestId,
              point, authority.authenticate, run => terminal(run, rows, live), fund.submission, fund.run, fund.encode, live, retained,
              at, runDefinitionCid => modelStopConfirmed(runRef(runDefinitionCid)));
            if (runtimeIsError(raw)) {
              const code = runtimeField(raw, 0);
              if (typeof code === 'string') throw Object.assign(new Error(code), {code});
            }
            const reply = checked(raw);
            const plan = runtimeField(reply, 0), kind = runtimeField(reply, 1);
            const target = runtimeUnboxedReferenceOption(runtimeField(reply, 2));
            if (plan === null || typeof plan !== 'object' || Reflect.has(plan, 'then') ||
                (kind !== 'accepted' && kind !== 'already_requested' && kind !== 'already_terminal')) throw unavailable();
            let result: WireRequestCancellation = Object.freeze({requestId, kind});
            if (target !== undefined) {
              const runDefinitionCid = runtimeField(target, 0), revision = runtimeField(target, 1);
              if (typeof runDefinitionCid !== 'string' || typeof revision !== 'number' ||
                  !Number.isSafeInteger(revision) || revision < 0) throw unavailable();
              result = Object.freeze({requestId, kind, ref: runRef(runDefinitionCid), revision});
            }
            if (kind === 'accepted') {
              const closedWaitingCheckpoint = runtimeField(reply, 3);
              const pendingEffect = runtimeUnboxedReferenceOption(runtimeField(reply, 4)) as CancelledEffect | undefined;
              if (typeof closedWaitingCheckpoint !== 'boolean') throw unavailable();
              stageCancellationStorage(rows, (...visit) => runtime.clientVisitNodeRequestCancellationStorage(plan, ...visit));
              staged = Object.freeze({plan, ref: result.ref, closedWaitingCheckpoint, pendingEffect});
            }
            if (!live()) throw unavailable();
            return result;
          });
        }, () => {rolledBack = true; return undefined;}));
      } catch (primary) {
        if (staged !== undefined && !rolledBack) {
          const pending = staged;
          try {
            const confirmed = journal.facts.recoverConfirmedWrite(primary, rows => {
              const live = scoped(rows);
              if (!live()) return false;
              return journal.epoch.withOriginal(rows, words => fund.body(journalNonnegativeI64(words)), authority =>
                runtime.clientConfirmNodeRequestCancellation(pending.plan, namespaceId, authorityScopeCid, requestId,
                  physicalReads(rows, fund)[0], authority.authenticate, fund.submission, fund.encode, live));
            });
            if (confirmed && pending.ref !== undefined) {
              stop(pending.ref, pending.closedWaitingCheckpoint, pending.pendingEffect);
            }
          } catch { /* Preserve the original unknown outcome and existing fence. */ }
        }
        throw primary;
      }
      if (staged?.ref !== undefined) stop(staged.ref, staged.closedWaitingCheckpoint, staged.pendingEffect);
      return response;
    },
    cancel(target: Lookup, attemptId: string, fund: Funding, current: () => boolean,
      publication: Publication, at: string, modelStopConfirmed: boolean,
      stop: (closedWaitingCheckpoint: boolean, pendingEffect?: CancelledEffect) => void): WireCancellationAttempt {
      let original: Readonly<{plan: object; stop: boolean; closedWaitingCheckpoint: boolean; pendingEffect?: CancelledEffect}> | undefined;
      let rolledBack = false;
      let wire: string;
      try {
        ({result: wire} = journal.facts.write(rows => publication.withCurrent(() =>
          selected(rows, target, fund, current, (saved, reads) => {
            const reply = checked(runtime.clientPrepareNodeValuesCancellation(saved, target.namespaceId, target.cancelId,
              target.expectedRevision, attemptId, maxRecords, publication.terminal, at, modelStopConfirmed, ...reads, fund.run, fund.encode, current));
            const wire = runtimeField(reply, 0);
            const plan = runtimeUnboxedReferenceOption(runtimeField(reply, 1));
            const stop = runtimeField(reply, 2);
            const closedWaitingCheckpoint = runtimeField(reply, 3) as boolean;
            const pendingEffect = runtimeUnboxedReferenceOption(runtimeField(reply, 4)) as CancelledEffect | undefined;
            if (typeof wire !== 'string' || typeof stop !== 'boolean') throw unavailable();
            if (plan !== undefined) {
              if (plan === null || typeof plan !== 'object' || Reflect.has(plan, 'then')) throw unavailable();
              stageCancellationStorage(rows, (...visit) => runtime.clientVisitNodeValuesCancellationStorage(plan, ...visit));
              original = Object.freeze({plan, stop, closedWaitingCheckpoint, pendingEffect});
            }
            if (current() !== true) throw unavailable();
            return wire;
          })), () => {rolledBack = true; return undefined;}));
      } catch (primary) {
        if (!rolledBack && original !== undefined) {
          try {
            const pending = original;
            let committed = false;
            const recovered = journal.facts.recoverConfirmedWrite(primary, rows =>
              runtime.clientRecoverNodeValuesCancellation(pending.plan, (namespace, key, low, high, body) =>
                rows.matchExact([{key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body}]),
              (namespace, key) => rows.observe({kind: 'key', key: {namespace, key}}) === undefined, current,
              () => {committed = true;}));
            if (recovered && committed && pending.stop) stop(pending.closedWaitingCheckpoint, pending.pendingEffect);
          } catch { /* The existing public attempt retains the original unknown reply. */ }
        }
        throw primary;
      }
      if (original?.stop) stop(original.closedWaitingCheckpoint, original.pendingEffect);
      return JSON.parse(wire) as WireCancellationAttempt;
    },
    lookup(target: Lookup, fund: Funding, current: () => boolean): WireCancellationLookup {
      const wire = journal.facts.read(rows => observe(rows, target, fund, current));
      return wire === undefined ? Object.freeze({kind: 'unknown', cancelRef: target}) : JSON.parse(wire) as WireCancellationLookup;
    },
  });
}
