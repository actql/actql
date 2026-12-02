import {bindNodeValuesDeliveryRuntime} from './client-values-delivery-write.mjs';
import {bindNodeValuesPublicationCommit} from './client-values-publication-commit.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {NodeValuesPublicationEvidence} from '../host-common/runtime-publication-validation-control.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, decodeJournalWord64, encodeJournalWord64, journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {bindNodeValuesSavedRead} from './client-values-saved-original.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {finishResultDeliverySink, ResultDeliveryError, SinkWriteFailure, writeResultDeliverySink} from '../host-common/result-delivery.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {AcceptedNodeValuesFirstWrite} from './client-values-first-write.mjs';
import type {SelectedNodeJournalInstallation} from './client-values-journal-adoption.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {prepareNodeValuesPublicationDatabase} from './client-values-publication-bootstrap.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';

type Database = ReturnType<ReturnType<typeof prepareNodeValuesPublicationDatabase>['open']>;
type ReadRows = Parameters<Parameters<Database['store']['read']>[0]>[0];
type WriteRows = Parameters<Parameters<Database['store']['write']>[0]>[0];
type DeliveryRuntime = ReturnType<typeof bindNodeValuesDeliveryRuntime>;
type OriginalDelivery = ReturnType<DeliveryRuntime['stage']>;
type FirstDelivery = Parameters<DeliveryRuntime['stage']>[1] & Readonly<{account(): unknown}>;
type PayloadCurrent = Readonly<{attemptId: string; observedAt: string; maxResults: number; account(): unknown}>;
type PrepareReadCodecs = (payloadBytes: number, rowCount: number, resultSchemaWire: string,
  resultFields: readonly string[]) => number;
type PayloadPreparation = PayloadCurrent & Readonly<{
  maxRowBytes: number;
  inputChunkBytes: number;
  prepareCodecs?: PrepareReadCodecs;
  serializer?: (original: unknown) => boolean;
}>;
type SavedAttempt = Readonly<{
  resultName: string; principal: string; purpose: string; attemptId: string; maxResults: number;
}>;
type SelectedPayload = Readonly<{original: object; materialGenerationCid: string; storeAuthorityCid: string;
  durableResultBindingCid: string; sha256: string; name: string; bytes: bigint; device: bigint; inode: bigint}>;
type PhysicalTerminal = Readonly<{original: object; receiptCid: string; receiptWire: string}>;
type DeliveryReceipt = Readonly<Pick<PhysicalTerminal, 'receiptCid' | 'receiptWire'>>;
type FailedOffer = Readonly<{kind: 'none' | 'not-invoked'}> |
  Readonly<{kind: 'invoked'; confirmed: number; possibleTail?: number}>;
type PayloadReader = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['preparePayloadReader']>;
type PayloadIO = Readonly<{
  prepareReader(assertCurrent: () => undefined): PayloadReader;
  limits: Parameters<PayloadReader['start']>[1];
  sink: Parameters<typeof writeResultDeliverySink>[0] & Parameters<typeof finishResultDeliverySink>[0];
  authorize(stage: 'read' | 'write' | 'finish' | 'receipt', confirmedBytes: bigint, nextBytes?: bigint):
    Promise<PayloadCurrent>;
  fundOffer(bytes: bigint): boolean;
  failedAt(): string;
  fundFrame?: (units: number) => boolean;
  signal?: AbortSignal;
}>;
type StoredPublication<Value> = Readonly<{kind: 'found'; value: Value}> | Readonly<{kind: 'not_found'}>;
type Journal = Pick<ReturnType<typeof openNodeValuesJournal>, 'withPublisherInstallation' | 'facts'>;
type PublicationControl = Pick<ReturnType<typeof runtimeCore>['publicationControl'],
  'withNodeValuesPublisherOriginals' | 'withNodeValuesCommitValidation'>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Stage = 'request' | 'commit' | 'return_committed';
type RunReference = Parameters<ReturnType<typeof bindNodeValuesPublicationCommit>['confirmCommittedOriginal']>[0];
type SavedFunding = Parameters<ReturnType<typeof bindNodeValuesSavedRead>>[3];
type ReadPhysical = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  missing: SynchronousRuntimeData) => SynchronousRuntimeData;
type StagePhysical = (visit: (put: (namespace: string, key: string, compare: boolean,
  low: number, high: number, body: Uint8Array) => boolean) => boolean) => readonly number[];
type PublisherFacts = Readonly<{
  stage: string; namespaceId: string; authorityScopeCid: string; runDefinitionCid: string;
  requestCid: string; indexCid?: string;
}>;
type PublisherOperation = Readonly<{
  first: AcceptedNodeValuesFirstWrite;
  request: object;
  attempt: object;
  principal: string;
  connection: string;
  control: PublicationControl;
  account(): unknown;
  current(): boolean;
  authorize(facts: PublisherFacts): boolean;
}>;
type Runtime = Readonly<{
  clientSelectNodeLocalPublicationStore(installation: SelectedNodeJournalInstallation,
    namespace: string, authority: string, observedAuthority: string, words: readonly number[]): unknown;
  clientNodeLocalPublicationStoreMatchesRun(original: object, installation: SelectedNodeJournalInstallation,
    request: object, retainedRequestCid: string, retainedBinding: string, observedAuthority: string,
    words: readonly number[]): boolean;
  clientInstallNodeValuesPublisher(first: AcceptedNodeValuesFirstWrite, store: object, request: object,
    attempt: object, principal: string, connection: string, account: () => unknown, current: () => boolean,
    authorize: (stage: string, namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
      requestCid: string, indexCid?: string) => boolean): unknown;
  clientCheckNodeValuesPublication(publisher: object, request: object, attempt: object, authority: string,
    stage: Stage, index?: object): unknown;
  clientWithNodeValuesStoredPublication(saved: object, installation: SelectedNodeJournalInstallation,
    store: object, namespace: string, observedAuthority: string, words: readonly number[],
    read: ReadPhysical, current: () => boolean, consume: (owner: object, view: object, index: object) => boolean): unknown;
  clientPrepareNodeValuesSdkPayload(delivery: OriginalDelivery, saved: object, account: unknown,
    owner: object, view: object, attemptId: string, observedAt: string, maxResults: number, maxRowBytes: number,
    inputChunkBytes: number, read: ReadPhysical, current: () => boolean,
    prepare?: PrepareReadCodecs, serializer?: (original: unknown) => boolean): unknown;
  clientObserveNodeValuesSdkPayloadCurrent(delivery: OriginalDelivery, payload: object, saved: object, account: unknown,
    owner: object, view: object, attemptId: string, observedAt: string, maxResults: number, read: ReadPhysical,
    current: () => boolean): unknown;
  clientStageNodeValuesSdkSuccess(delivery: OriginalDelivery, payload: object, saved: object, account: unknown,
    owner: object, view: object, attemptId: string, observedAt: string, maxResults: number, read: ReadPhysical,
    stage: StagePhysical, current: () => boolean): unknown;
  clientStageNodeValuesSdkFailure(delivery: OriginalDelivery, payload: object | undefined, cancelled: boolean,
    disposition: number, confirmed: number, possibleTail: number | undefined, observedAt: string,
    read: ReadPhysical, stage: StagePhysical, current: () => boolean): unknown;
  clientObserveNodeValuesSdkFailure(delivery: OriginalDelivery, terminal: object, read: ReadPhysical,
    current: () => boolean): unknown;
  clientObserveNodeValuesSdkTerminal(delivery: OriginalDelivery, payload: object, terminal: object, saved: object,
    account: unknown, owner: object, view: object, attemptId: string, maxResults: number, read: ReadPhysical,
    current: () => boolean): unknown;
  clientNodeValuesSdkPayloadSteps(payload: object): unknown;
  clientReadNodeValuesSdkDeliveryAttempt(saved: object, owner: object, view: object, resultName: string,
    principal: string, purpose: string, attemptId: string, maxResults: number, read: ReadPhysical,
    current: () => boolean): unknown;
}>;

type PublicationReadPoint = Readonly<{key: Readonly<{namespace: string; key: string}>}> &
  (Readonly<{kind: 'absent'}> | Readonly<{kind: 'present'; revision: bigint; body: Uint8Array}>);

function physicalPayloadRead(rows: ReadRows, fund: SavedFunding,
  retainPoint?: (point: PublicationReadPoint) => void): ReadPhysical {
  const read = bindDeliveryStorageRead(rows, fund.body);
  return (namespace, key, low, high, present, missing) => {
    const found = read(namespace, key, [low, high]);
    if (retainPoint !== undefined) {
      retainPoint(found === undefined
        ? {kind: 'absent', key: {namespace, key}}
        : {kind: 'present', key: {namespace, key}, revision: journalNonnegativeI64(found.revision), body: found.body});
    }
    return found === undefined ? missing : present(found.key, ...found.revision, found.body);
  };
}

function physicalTerminalWrite(rows: WriteRows): StagePhysical {
  return visit => {
    const revisions: number[] = [];
    if (!rows.matchExact([]) || !visit((namespace, key, compare, low, high, body) => {
      const revision = compare
        ? rows.compareExchange({namespace, key}, journalNonnegativeI64([low, high]), body)
        : rows.insert({namespace, key}, body);
      revisions.push(...encodeJournalWord64(revision, 'i64'));
      return true;
    })) {
      throw new TypeError('InvalidClientNodeValuesTerminalPlan');
    }
    return revisions;
  };
}

function selectedTerminal(raw: unknown): PhysicalTerminal {
  const original = runtimeField(raw, 0), receiptCid = runtimeField(raw, 1), receiptWire = runtimeField(raw, 2);
  if (original === null || typeof original !== 'object' || Reflect.has(original, 'then') ||
      typeof receiptCid !== 'string' || typeof receiptWire !== 'string') {
    throw new TypeError('InvalidClientNodeValuesTerminal');
  }
  return Object.freeze({original, receiptCid, receiptWire});
}

function payloadSteps(raw: unknown) {
  const prepare = runtimeField(raw, 0), feed = runtimeField(raw, 1), confirm = runtimeField(raw, 2),
    grow = runtimeField(raw, 3);
  if (typeof prepare !== 'function' || typeof feed !== 'function' || typeof confirm !== 'function') {
    throw new TypeError('InvalidClientNodeValuesPayloadSteps');
  }
  return {
    prepare() {
      if (checked(prepare()) !== undefined) throw new TypeError('InvalidClientNodeValuesPayloadSteps');
    },
    grow(bytes: number, fund: (units: number) => boolean) {
      if (typeof grow !== 'function' || checked(grow(bytes, fund)) !== undefined)
        throw new TypeError('InvalidClientNodeValuesPayloadSteps');
    },
    feed(chunk: Uint8Array, eof: boolean) {
      const bytes = checked(feed(chunk, eof));
      if (!(bytes instanceof Uint8Array)) throw new TypeError('InvalidClientNodeValuesPayloadSteps');
      return bytes;
    },
    confirm(empty: boolean) {
      const words = checked(confirm(empty));
      if (!Array.isArray(words) || words.length !== 2) throw new TypeError('InvalidClientNodeValuesPayloadSteps');
      return journalNonnegativeI64([words[0], words[1]]);
    },
  };
}

function selectedPayload(raw: unknown): SelectedPayload {
  const original = runtimeField(raw, 0);
  const material = runtimeField(raw, 1), authority = runtimeField(raw, 2);
  const binding = runtimeField(raw, 3), digest = runtimeField(raw, 4);
  const name = runtimeField(raw, 5);
  const words = runtimeField(raw, 6);
  if (original === null || typeof original !== 'object' || Reflect.has(original, 'then') ||
      typeof material !== 'string' || typeof authority !== 'string' || typeof binding !== 'string' ||
      typeof digest !== 'string' || typeof name !== 'string' || !Array.isArray(words) || words.length !== 6) {
    throw new TypeError('InvalidClientNodeValuesSdkPayload');
  }
  return Object.freeze({original, materialGenerationCid: material, storeAuthorityCid: authority,
    durableResultBindingCid: binding, sha256: digest, name, bytes: journalNonnegativeI64([words[0], words[1]]),
    device: decodeJournalWord64(words[2], words[3], 'u64'), inode: decodeJournalWord64(words[4], words[5], 'u64')});
}

function physicalWords(database: Database) {
  const {installationRoot, managedRoot, database: file} = database.observePhysical();
  return [installationRoot, managedRoot, file].flatMap(({device, inode}) =>
    [...encodeJournalWord64(device, 'u64'), ...encodeJournalWord64(inode, 'u64')]);
}

// The Publisher has already selected its physical database under the shared
// state lease. Authority is read from that adopted Publisher before each use.
export function bindNodeValuesPublicationInstallation(
  moon: unknown, journal: Journal, database: Database,
  namespace: string, authority: string, observeAuthority: () => string,
) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientSelectNodeLocalPublicationStore !== 'function' ||
      typeof runtime.clientNodeLocalPublicationStoreMatchesRun !== 'function') {
    throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
  }
  const original = journal.withPublisherInstallation(moon, installation => {
    const selected = checked(runtime.clientSelectNodeLocalPublicationStore(installation, namespace, authority,
      observeAuthority(), physicalWords(database)));
    if (typeof selected !== 'object' || selected === null) {
      throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
    }
    return selected as object & Readonly<{then?: never}>;
  });
  function withPublicationScope<Rows extends ReadRows, Value extends SynchronousRuntimeData>(ref: RunReference,
    authorizedCurrent: () => boolean, fund: SavedFunding,
    useScope: (use: (rows: Rows) => StoredPublication<Value>) => StoredPublication<Value>,
    consume: (saved: object, owner: object, view: object, index: object, rows: Rows, current: () => boolean,
      read: ReadPhysical) => Value,
    retainPoint?: (point: PublicationReadPoint) => void,
  ): StoredPublication<Value> {
    if (typeof runtime.clientWithNodeValuesStoredPublication !== 'function') {
      throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
    }
    const selectedPhysical = database.observePhysical();
    const current = () => ref.namespaceId === namespace && authorizedCurrent() === true &&
      database.observePhysical() === selectedPhysical && observeAuthority() === authority;
    if (!current()) throw new TypeError('Publication Store original changed');
    const readSaved = bindNodeValuesSavedRead(moon);
    return journal.facts.read(journalRows => journal.withPublisherInstallation(moon, (installation, policy) => {
      if (policy === undefined) throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
      const saved = readSaved(ref, journalRows, current, fund, policy);
      return useScope(rows => {
        const read = physicalPayloadRead(rows, fund, retainPoint);
        const scopedCurrent = () => {
          journalRows.matchExact([]);
          rows.matchExact([]);
          return current();
        };
        let observation: Readonly<{value: Value}> | undefined;
        let failure: Readonly<{cause: unknown}> | undefined;
        const raw = runtime.clientWithNodeValuesStoredPublication(saved.original, installation, original, namespace,
          observeAuthority(), physicalWords(database), read, scopedCurrent, (owner, view, index) => {
            try {
              observation = {value: consume(saved.original, owner, view, index, rows, scopedCurrent, read)};
              return true;
            } catch (cause) {
              failure = {cause};
              return false;
            }
          });
        if (failure !== undefined) throw failure.cause;
        const disposition = checked(raw);
        if (disposition === 2) {
          throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
        }
        if (disposition === 0) return Object.freeze({kind: 'not_found' as const});
        if (disposition === 1 && observation !== undefined) {
          return Object.freeze({kind: 'found' as const, value: observation.value});
        }
        throw new TypeError('InvalidClientNodeValuesStoredPublication');
      });
    }));
  }
  const liveDeliveries = new WeakSet<OriginalDelivery>();
  const livePayloads = new WeakMap<SelectedPayload, OriginalDelivery>();
  const terminalEntered = new WeakSet<SelectedPayload>();
  const unacknowledgedTerminal = new WeakMap<SelectedPayload, PhysicalTerminal>();
  function recordSuccessfulPayload(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
    authorizedCurrent: () => boolean, fund: SavedFunding, operation: PayloadCurrent): DeliveryReceipt {
    let original: PhysicalTerminal | undefined;
    let commitObserved = false;
    let commitUnknown = false;
    try {
      const stored = withPublicationScope<WriteRows, PhysicalTerminal>(ref, authorizedCurrent, fund,
        use => {
          try {
            const value = database.store.write(use);
            commitObserved = value.kind === 'found';
            return value;
          } catch (cause) {
            commitUnknown = (cause as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown';
            throw cause;
          }
        }, (saved, owner, view, _, rows, current) => {
          original = selectedTerminal(checked(runtime.clientStageNodeValuesSdkSuccess(delivery, payload.original,
            saved, operation.account(), owner, view, operation.attemptId, operation.observedAt, operation.maxResults,
            physicalPayloadRead(rows, fund), physicalTerminalWrite(rows), current)));
          return original;
        });
      if (stored.kind === 'found') {
        const {receiptCid, receiptWire} = stored.value;
        return Object.freeze({receiptCid, receiptWire});
      }
      throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
    } catch (cause) {
      if (original !== undefined && (commitObserved || commitUnknown)) {
        unacknowledgedTerminal.set(payload, original);
      }
      throw cause;
    }
  }
  const failedDeliveries = new WeakSet<OriginalDelivery>();
  function recordFailedPayload(delivery: OriginalDelivery, payload: SelectedPayload | undefined,
    fund: SavedFunding, cause: unknown, failedAt: () => string, cancelled: boolean, offer: FailedOffer) {
    if (!liveDeliveries.has(delivery) || failedDeliveries.has(delivery) ||
        payload !== undefined && livePayloads.get(payload) !== delivery ||
        typeof runtime.clientStageNodeValuesSdkFailure !== 'function' ||
        typeof runtime.clientObserveNodeValuesSdkFailure !== 'function') {
      throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
    }
    failedDeliveries.add(delivery);
    const selected = database.observePhysical();
    const disposition = offer.kind === 'none' ? 0 : offer.kind === 'not-invoked' ? 1 : 2;
    const observedAt = failedAt();
    let terminal: object | undefined;
    let reconciliationRequired = false, pending = true;
    const custody = (rows: ReadRows) => () =>
      rows.matchExact([]) && observeAuthority() === authority && database.observePhysical() === selected;
    const reconcile = () => journal.withPublisherInstallation(moon, () =>
      database.store.read(rows => {
        const current = custody(rows);
        if (!current() || checked(runtime.clientObserveNodeValuesSdkFailure(delivery, terminal!,
            physicalPayloadRead(rows, fund), current)) !== undefined || !current()) {
          throw new TypeError('ClientNodeValuesTerminalObservationUnavailable');
        }
        return undefined;
      }));
    try {
      journal.withPublisherInstallation(moon, () => database.store.write(rows => {
        const current = custody(rows);
        if (!current()) throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
        const original = checked(runtime.clientStageNodeValuesSdkFailure(delivery, payload?.original, cancelled,
          disposition, offer.kind === 'invoked' ? offer.confirmed : 0,
          offer.kind === 'invoked' ? offer.possibleTail : undefined, observedAt,
          physicalPayloadRead(rows, fund), physicalTerminalWrite(rows), current));
        if (original === null || typeof original !== 'object' || Reflect.has(original, 'then') || !current()) {
          throw new TypeError('InvalidClientNodeValuesTerminal');
        }
        terminal = original;
        return undefined;
      }));
      return;
    } catch (primary) {
      reconciliationRequired = terminal !== undefined &&
        (primary as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown';
      if (reconciliationRequired) {
        try {reconcile(); return;} catch { /* Keep the same uncertain terminal. */ }
      }
      throw Object.assign(new ResultDeliveryError('ResultDeliveryFailed', cause), {
        cleanupPending: true, cleanupErrors: Object.freeze([primary]),
        cleanupHandle: Object.freeze({
          status: () => Object.freeze({pending}),
          retry() {
            if (pending && reconciliationRequired) {
              try {reconcile(); pending = false;} catch { /* The original Write remains uncertain. */ }
            }
            return Object.freeze({pending});
          },
        }),
      });
    }
  }
  const installation = Object.freeze({
    publisher(operation: PublisherOperation) {
      if (typeof runtime.clientInstallNodeValuesPublisher !== 'function' ||
          typeof runtime.clientCheckNodeValuesPublication !== 'function') {
        throw new TypeError('ClientNodeValuesPublisherUnavailable');
      }
      const {first, request, attempt, principal, connection, control, account, current, authorize} = operation;
      const selectedPhysical = database.observePhysical();
      const requireCurrent = () => journal.withPublisherInstallation(moon, () =>
        current() === true && observeAuthority() === authority && database.observePhysical() === selectedPhysical);
      const port = control.withNodeValuesPublisherOriginals(request, attempt, undefined, (request, attempt) => {
        const value = checked(runtime.clientInstallNodeValuesPublisher(first, original, request, attempt,
          principal, connection, account, requireCurrent,
          (stage, namespaceId, authorityScopeCid, runDefinitionCid, requestCid, indexCid) => authorize(
            Object.freeze({stage, namespaceId, authorityScopeCid, runDefinitionCid, requestCid, indexCid})) === true));
        if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
          throw new TypeError('ClientNodeValuesPublisherUnavailable');
        }
        return value as object & Readonly<{then?: never}>;
      });
      function check(stage: Stage, index?: object): undefined {
        return control.withNodeValuesPublisherOriginals(request, attempt, index, (request, attempt, index) => {
          if (checked(runtime.clientCheckNodeValuesPublication(port, request, attempt, authority, stage, index)) !== undefined) {
            throw new TypeError('InvalidClientNodeValuesPublisherReply');
          }
          return undefined;
        });
      }
      function assertCurrent(): undefined {
        if (!requireCurrent()) throw new TypeError('Publication Store original changed');
        return undefined;
      }
      let commitEntered = false;
      let returned: ReturnType<typeof bindNodeValuesPublicationCommit> | undefined;
      let commitFailure: Readonly<{cause: unknown}> | undefined;
      return Object.freeze({
        check,
        confirmCommittedOriginal(ref: RunReference) {
          if (returned !== undefined) return returned.confirmCommittedOriginal(ref);
          if (commitFailure !== undefined) throw commitFailure.cause;
          if (commitEntered) throw Object.assign(new Error('PublicationCommitObservationPending'),
            {code: 'PublicationCommitObservationPending'});
          return undefined;
        },
        commit(evidence: NodeValuesPublicationEvidence, index: object,
          sealed: readonly SealedNodeValuesPayload[], schemas: readonly string[], limits: WireLimits) {
          if (commitEntered) throw new TypeError('Original Node publication commit already attempted');
          assertCurrent();
          commitEntered = true;
          const same = bindNodeValuesPublicationCommit(moon, database, assertCurrent, stage => check(stage, index));
          const originals = sealed.slice();
          const schemaWires = schemas.slice();
          return control.withNodeValuesCommitValidation(evidence, request, attempt, index, assertCurrent,
            validation => same.commit(validation, schemaWires, originals, limits)).then(observed => {
              returned = same;
              return observed;
            }, cause => {
              commitFailure = {cause};
              throw cause;
            });
        },
      });
    },
    withStoredPublication<Value extends SynchronousRuntimeData>(ref: RunReference,
      authorizedCurrent: () => boolean, fund: SavedFunding,
      consume: (owner: object, view: object, index: object) => Value) {
      return withPublicationScope<ReadRows, Value>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (_, owner, view, index) => consume(owner, view, index));
    },
    withStoredPublicationObservation<Value extends SynchronousRuntimeData>(ref: RunReference,
      authorizedCurrent: () => boolean, fund: SavedFunding,
      consume: (owner: object, view: object, index: object, read: ReadPhysical) => Value) {
      const physical = database.observePhysical();
      const points: PublicationReadPoint[] = [];
      const stored = withPublicationScope<ReadRows, Value>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (_, owner, view, index, _rows, _current, read) =>
          consume(owner, view, index, read), point => { points.push(point); });
      const assertCurrent = () => {
        if (authorizedCurrent() !== true || database.observePhysical() !== physical ||
            observeAuthority() !== authority) {
          throw Object.assign(new Error('RunStateAccessDenied'), {code: 'RunStateAccessDenied'});
        }
      };
      return Object.freeze({stored,
        withCurrent<Result extends SynchronousRuntimeData>(use: () => Result): Result {
          assertCurrent();
          return database.store.read(rows => {
            assertCurrent();
            for (const point of points) {
              const matches = point.kind === 'present' ? rows.matchExact([point]) :
                rows.observe({kind: 'key', key: point.key}) === undefined;
              if (!matches) {
                throw Object.assign(new Error('RunStateObservationChanged'), {code: 'RunStateObservationChanged'});
              }
            }
            const result = use();
            assertCurrent();
            return result;
          });
        },
      });
    },
    readDeliveryAttemptWire(ref: RunReference, authorizedCurrent: () => boolean, fund: SavedFunding,
      operation: SavedAttempt): string {
      if (typeof runtime.clientReadNodeValuesSdkDeliveryAttempt !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      const stored = withPublicationScope<ReadRows, string>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (saved, owner, view, _, rows, current) => {
          const {resultName, principal, purpose, attemptId, maxResults} = operation;
          const wire = checked(runtime.clientReadNodeValuesSdkDeliveryAttempt(saved, owner, view, resultName,
            principal, purpose, attemptId, maxResults, physicalPayloadRead(rows, fund), current));
          if (typeof wire !== 'string') throw new TypeError('InvalidClientNodeValuesDeliveryObservation');
          return wire;
        });
      if (stored.kind !== 'found') {
        throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
      }
      return stored.value;
    },
    stageFirstDelivery(ref: RunReference, authorizedCurrent: () => boolean, fund: SavedFunding, operation: FirstDelivery) {
      const driver = bindNodeValuesDeliveryRuntime(moon);
      let original: ReturnType<DeliveryRuntime['stage']> | undefined;
      let physicalCommitted = false;
      let physicalReplyLost = false;
      try {
        const stored = withPublicationScope<WriteRows, ReturnType<DeliveryRuntime['stage']>>(
          ref, authorizedCurrent, fund,
          use => {
            try {
              const value = database.store.write(use);
              physicalCommitted = value.kind === 'found';
              return value;
            } catch (cause) {
              physicalReplyLost = (cause as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown';
              throw cause;
            }
          },
          (saved, owner, view, _, rows, current) => {
            original = driver.stage({saved, owner, view, account: operation.account()},
              operation, rows, fund.body, current);
            return original;
          });
        if (stored.kind === 'found') {
          driver.acknowledge(stored.value, true);
          liveDeliveries.add(stored.value);
        }
        return stored;
      } catch (cause) {
        if (original !== undefined && (physicalCommitted || physicalReplyLost)) {
          try { driver.acknowledge(original, false); }
          catch { /* Preserve the first return failure from the owned scope. */ }
        }
        throw cause;
      }
    },
    preparePayload(ref: RunReference, delivery: OriginalDelivery, authorizedCurrent: () => boolean, fund: SavedFunding,
      operation: PayloadPreparation) {
      if (!liveDeliveries.has(delivery) || typeof runtime.clientPrepareNodeValuesSdkPayload !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      const selected = withPublicationScope<ReadRows, SelectedPayload>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (saved, owner, view, _, rows, current) =>
          selectedPayload(checked(runtime.clientPrepareNodeValuesSdkPayload(delivery, saved, operation.account(), owner, view,
            operation.attemptId, operation.observedAt, operation.maxResults, operation.maxRowBytes, operation.inputChunkBytes,
            physicalPayloadRead(rows, fund), current, operation.prepareCodecs, operation.serializer))));
      if (selected.kind === 'found') livePayloads.set(selected.value, delivery);
      return selected;
    },
    observePayloadCurrent(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
      authorizedCurrent: () => boolean, fund: SavedFunding, operation: PayloadCurrent) {
      if (livePayloads.get(payload) !== delivery || typeof runtime.clientObserveNodeValuesSdkPayloadCurrent !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      return withPublicationScope<ReadRows, undefined>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (saved, owner, view, _, rows, current) => {
          if (checked(runtime.clientObserveNodeValuesSdkPayloadCurrent(delivery, payload.original, saved, operation.account(),
              owner, view, operation.attemptId, operation.observedAt, operation.maxResults,
              physicalPayloadRead(rows, fund), current)) !== undefined) {
            throw new TypeError('InvalidClientNodeValuesDeliveryObservation');
          }
          return undefined;
        });
    },
    failBeforePayload(delivery: OriginalDelivery, fund: SavedFunding, cause: unknown,
        failedAt: () => string, cancelled: boolean) {
      return recordFailedPayload(delivery, undefined, fund, cause, failedAt, cancelled, {kind: 'none'});
    },
    async deliverPayload(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
      authorizedCurrent: () => boolean, fund: SavedFunding, io: PayloadIO): Promise<DeliveryReceipt> {
      if (livePayloads.get(payload) !== delivery || terminalEntered.has(payload) ||
          typeof runtime.clientStageNodeValuesSdkSuccess !== 'function' ||
          typeof runtime.clientNodeValuesSdkPayloadSteps !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      terminalEntered.add(payload);
      const steps = payloadSteps(runtime.clientNodeValuesSdkPayloadSteps(payload.original));
      let confirmed = 0n;
      let offered: FailedOffer = {kind: 'none'};
      let readerClosed = true;
      let terminalAttempted = false;
      const current = (): undefined => {
        io.signal?.throwIfAborted();
        if (authorizedCurrent() !== true) throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
        return undefined;
      };
      const observe = (operation: PayloadCurrent): undefined => {
        current();
        if (installation.observePayloadCurrent(ref, delivery, payload, authorizedCurrent, fund, operation).kind
            !== 'found') throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
        return undefined;
      };
      async function offer(chunk: Uint8Array, eof: boolean) {
        current();
        if (io.fundFrame !== undefined) steps.grow(chunk.length, io.fundFrame);
        const output = steps.feed(chunk, eof);
        if (output.byteLength !== 0) {
          const extent = BigInt(output.byteLength);
          offered = {kind: 'not-invoked'};
          observe(await io.authorize('write', confirmed, confirmed + extent));
          if (io.fundOffer(extent) !== true) throw new RangeError('DeliveryStorageReadCapacityExceeded');
          const detached = Buffer.from(output);
          try {
            await writeResultDeliverySink(io.sink, detached, io.signal);
            offered = {kind: 'invoked', confirmed: output.byteLength};
          } catch (cause) {
            if (cause instanceof SinkWriteFailure) offered = {kind: 'invoked', confirmed: cause.confirmedBytes,
              possibleTail: cause.possibleUnconfirmedMaxBytes};
            throw cause;
          }
        }
        confirmed = steps.confirm(output.byteLength === 0);
        offered = {kind: 'none'};
        current();
      }
      try {
        observe(await io.authorize('read', confirmed));
        steps.prepare();
        const reader = io.prepareReader(current);
        readerClosed = false;
        let readerFailure: Readonly<{cause: unknown}> | undefined;
        try {
          await reader.start(payload, io.limits, async chunk => {
            await offer(chunk, false);
            steps.prepare();
          }, io.signal);
        } catch (cause) {
          readerFailure = {cause};
        }
        readerClosed = await reader.close() === true;
        if (!readerClosed) {
          throw Object.assign(new Error('PublicationStoreCleanupPending', {cause: readerFailure?.cause}),
            {code: 'PublicationStoreCleanupPending', cleanupPending: true});
        }
        if (readerFailure !== undefined) throw readerFailure.cause;
        await offer(new Uint8Array(), true);
        observe(await io.authorize('finish', confirmed));
        await finishResultDeliverySink(io.sink, io.signal);
        const returned = await io.authorize('receipt', confirmed);
        current();
        terminalAttempted = true;
        return recordSuccessfulPayload(ref, delivery, payload, authorizedCurrent, fund, returned);
      } catch (cause) {
        if (readerClosed && !terminalAttempted)
          recordFailedPayload(delivery, payload, fund, cause, io.failedAt, io.signal?.aborted === true, offered);
        throw cause;
      }
    },
    observeSuccessfulPayload(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
      authorizedCurrent: () => boolean, fund: SavedFunding, operation: PayloadCurrent) {
      const terminal = unacknowledgedTerminal.get(payload);
      if (livePayloads.get(payload) !== delivery || terminal === undefined ||
          typeof runtime.clientObserveNodeValuesSdkTerminal !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      const stored = withPublicationScope<ReadRows, undefined>(ref, authorizedCurrent, fund,
        use => database.store.read(use), (saved, owner, view, _, rows, current) => {
          if (checked(runtime.clientObserveNodeValuesSdkTerminal(delivery, payload.original, terminal.original, saved,
              operation.account(), owner, view, operation.attemptId, operation.maxResults,
              physicalPayloadRead(rows, fund), current)) !== undefined) {
            throw new TypeError('InvalidClientNodeValuesTerminalObservation');
          }
          return undefined;
        });
      if (stored.kind !== 'found') throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      unacknowledgedTerminal.delete(payload);
      return Object.freeze({receiptCid: terminal.receiptCid, receiptWire: terminal.receiptWire});
    },
    matchesRun(request: object, retainedRequestCid: string, retainedBinding: string) {
      return journal.withPublisherInstallation(moon, installation =>
        runtime.clientNodeLocalPublicationStoreMatchesRun(original, installation, request, retainedRequestCid,
          retainedBinding, observeAuthority(), physicalWords(database)) === true);
    },
  });
  return installation;
}
