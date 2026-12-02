import {createHash, randomBytes} from 'node:crypto';
import {bindNodeValuesDeliveryRuntime} from './client-values-delivery-write.mjs';
import {bindNodeValuesPublicationCommit} from './client-values-publication-commit.mjs';
import {selectManifestReadConsumption} from './client-values-manifest-read.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {NodeValuesPublicationEvidence} from '../host-common/runtime-publication-validation-control.mjs';
import {captureCompletedEffectFreePublicationEvidence} from '../host-common/completed-run-publication.mjs';
import type {prepareCompletedEffectFreeRunPublication} from '../host-common/run-publication-preflight.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, decodeJournalWord64, encodeJournalWord64, journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {bindJournalSavedRunRead, type SavedReadPoint} from './client-saved-run-original.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {finishResultDeliverySink, ResultDeliveryError, SinkWriteFailure, writeResultDeliverySink} from '../host-common/result-delivery.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {AcceptedNodeValuesFirstWrite} from './client-values-first-write.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {SelectedNodeJournalInstallation} from './client-values-journal-adoption.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {prepareNodeValuesPublicationDatabase} from './client-values-publication-bootstrap.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';
import type {runInstalledStrategy} from '../host-common/strategy.mjs';
import type {PublicationContract} from '../store-local/publication-contract-store.mjs';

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
type ObservePreparedPayload = (account: unknown, attemptId: string, observedAt: string,
  read: ReadPhysical, current: () => boolean) => unknown;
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
  finishReadFunding(): void;
  holdTerminalReadMetadata(bytes: number, fundShortage?: true): void;
  failedAt(): string;
  fundFrame(units: number): boolean;
  fundRow(wire: string): PromiseLike<unknown>;
  signal?: AbortSignal;
}>;
type StoredPublication<Value> = Readonly<{kind: 'found'; value: Value}> | Readonly<{kind: 'not_found'}>;
type Journal = Pick<ReturnType<typeof openNodeValuesJournal>, 'withPublisherInstallation' | 'facts'>;
type PublicationControl = Pick<ReturnType<typeof runtimeCore>['publicationControl'],
  'withNodeValuesPublisherOriginals' | 'withNodeValuesCommitValidation' | 'withNodeResultPayloadOriginals' |
  'inspectNodeValuesResultDescriptionOriginals' | 'resultRetentionClockContractCid' | 'trustedClockNotBefore'>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Stage = 'request' | 'commit' | 'return_committed';
type RunReference = Parameters<ReturnType<typeof bindNodeValuesPublicationCommit>['confirmCommittedOriginal']>[0];
type SavedFunding = Parameters<ReturnType<typeof bindJournalSavedRunRead>>[3] & Readonly<{
  withCaptureScratch?<Value extends SynchronousRuntimeData>(use: (reserve: (peak: number) => boolean) => Value): Value;
  tryRetainCapture?(bytes: number): boolean;
}>;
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
type BindPayloadStorage = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['bindPayloadStorage']>;
type ResultPayload = Readonly<{
  host: object;
  output: object;
  definition: object;
  invocation: object;
  retention: object;
  maxBytes: number;
  limits: WireLimits;
  bindStorage: BindPayloadStorage;
  signal?: AbortSignal;
}>;
type CaptureEvidence = typeof captureCompletedEffectFreePublicationEvidence;
type CapturedPlan = Omit<Parameters<CaptureEvidence>[0], 'definitions' | 'control' | 'signal'> &
  Readonly<{outputLimits: Readonly<{maxWireBytes: number}>}>;
type OriginalPreflight = ReturnType<typeof prepareCompletedEffectFreeRunPublication>;
type Execution = Pick<Awaited<ReturnType<typeof runInstalledStrategy>>,
  'status' | 'resultInventory' | 'publicationInventory' | 'publicationPreflight' | 'retainPublicationResult'>;
type FullPublicationControl = ReturnType<typeof runtimeCore>['publicationControl'];

function capturedContract(value: unknown): ReturnType<FullPublicationControl['inspectNodeValuesSealedBinding']> {
  const contract = value as ReturnType<FullPublicationControl['inspectNodeValuesSealedBinding']> | undefined;
  if (contract === undefined || typeof contract?.name !== 'string' || typeof contract.identityField !== 'string' ||
      typeof contract.identity !== 'string' || typeof contract.wire !== 'string') {
    throw new TypeError('InvalidClientNodeValuesPublicationContract');
  }
  return contract;
}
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
  clientPrepareNodeValuesResultPayload(host: object, output: object, publisher: object,
    request: object, attempt: object, definition: object, invocation: object, retention: object,
    authority: string, material: string, maxBytes: number,
    accept: (material: string, body: Uint8Array, bytes: number, bodyLimit: number,
      fileName: string, digest: string, namespace: string) => boolean): unknown;
  clientWithNodeValuesStoredPublication(saved: object, installation: SelectedNodeJournalInstallation,
    store: object, namespace: string, observedAuthority: string, words: readonly number[],
    read: ReadPhysical, current: () => boolean, maxResults: number, maxCaptureBytes: number,
    reserve: (cost: number) => boolean, reserveCapture: (cost: number) => boolean,
    makeCaptureRead: (reserveBody: (low: number, high: number) => boolean) => ReadPhysical,
    consume: (owner: object, view: object, index: object) => boolean): unknown;
  clientObserveNodeValuesRequestCancellationPublication(run: object, installation: SelectedNodeJournalInstallation,
    store: object, namespace: string, observedAuthority: string, words: readonly number[],
    read: ReadPhysical, current: () => boolean): unknown;
  clientAuthorizeNodeValuesInstalledResult(policy: object, saved: object, owner: object, view: object,
    account: unknown, resultName: string): boolean;
  clientReadNodeValuesResultDescriptionOriginals(owner: object, view: object, resultName: string, maxResults: number,
    read: ReadPhysical, current: () => boolean): unknown;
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
  clientStageNodeValuesSdkSuccessFromOriginal?(delivery: OriginalDelivery, payload: object, account: unknown,
    attemptId: string, observedAt: string, read: ReadPhysical, stage: StagePhysical, current: () => boolean,
    hold: (bytes: number) => void): unknown;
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

type ObservedRows = Pick<ReadRows, 'matchExact' | 'observe'>;

function originalPointsMatch(rows: ObservedRows, points: Iterable<SavedReadPoint>): boolean {
  const present = [];
  for (const point of points) {
    if (point.kind === 'present') present.push(point);
    else if (rows.observe({kind: 'key', key: point.key}) !== undefined) return false;
  }
  return rows.matchExact(present);
}

function physicalPayloadRead(rows: ReadRows, fund: SavedFunding,
  retainPoint?: (point: SavedReadPoint) => void, fundBody = fund.body): ReadPhysical {
  const read = bindDeliveryStorageRead(rows, fundBody);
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

function physicalTerminalWrite(rows: WriteRows, hold?: (bytes: number) => void): StagePhysical {
  return visit => {
    const revisions: number[] = [];
    let bodyBytes = 0;
    if (!rows.matchExact([]) || !visit((namespace, key, compare, low, high, body) => {
      bodyBytes += body.byteLength;
      const revision = compare
        ? rows.compareExchange({namespace, key}, journalNonnegativeI64([low, high]), body)
        : rows.insert({namespace, key}, body);
      revisions.push(...encodeJournalWord64(revision, 'i64'));
      return true;
    })) {
      throw new TypeError('InvalidClientNodeValuesTerminalPlan');
    }
    hold?.(bodyBytes);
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
    frame(chunk: Uint8Array, eof: boolean) {
      const selected = checked(feed(chunk, eof));
      const rows = runtimeField(selected, 0), encode = runtimeField(selected, 1);
      if (!Array.isArray(rows) || rows.some(row => typeof row !== 'string') || typeof encode !== 'function') {
        throw new TypeError('InvalidClientNodeValuesPayloadSteps');
      }
      return {
        rows: rows as readonly string[],
        encode() {
          const bytes = checked(encode());
          if (!(bytes instanceof Uint8Array)) throw new TypeError('InvalidClientNodeValuesPayloadSteps');
          return bytes;
        },
      };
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
  namespace: string, authority: string, observeAuthority: () => string, maxResults: number, maxCaptureBytes: number,
  observeAccount?: () => unknown,
) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientSelectNodeLocalPublicationStore !== 'function' ||
      typeof runtime.clientNodeLocalPublicationStoreMatchesRun !== 'function') {
    throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
  }
  const {original, usesInstalledResultAuthority} = journal.withPublisherInstallation(moon, (installation, policy) => {
    if (policy === undefined) throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
    const selected = checked(runtime.clientSelectNodeLocalPublicationStore(installation, namespace, authority,
      observeAuthority(), physicalWords(database)));
    if (typeof selected !== 'object' || selected === null) {
      throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
    }
    return Object.freeze({original: selected as object & Readonly<{then?: never}>,
      usesInstalledResultAuthority: !policy.namedResultAuthority});
  });
  const deny = (): never => {
    throw Object.assign(new Error('ResultAccessDenied'), {code: 'ResultAccessDenied'});
  };
  function withPublicationScope<Rows extends ReadRows, Value extends SynchronousRuntimeData>(ref: RunReference,
    authorizedCurrent: () => boolean, fund: SavedFunding,
    useScope: (use: (rows: Rows) => StoredPublication<Value>) => StoredPublication<Value>,
    consume: (saved: object, owner: object, view: object, index: object, rows: Rows, current: () => boolean,
      read: ReadPhysical) => Value,
    retainPoint?: (point: SavedReadPoint) => void,
    requiredResult?: string,
    retainJournalPoint?: (point: SavedReadPoint) => void,
    retainCapturePoint?: (point: SavedReadPoint) => void,
  ): StoredPublication<Value> {
    if (typeof runtime.clientWithNodeValuesStoredPublication !== 'function') {
      throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
    }
    const selectedPhysical = database.observePhysical();
    const current = () => ref.namespaceId === namespace && authorizedCurrent() === true &&
      database.observePhysical() === selectedPhysical && observeAuthority() === authority;
    if (!current()) throw new TypeError('Publication Store original changed');
    const readSaved = bindJournalSavedRunRead(moon);
    let captureReturned = false;
    const readScope = (reserveCapture: (cost: number) => boolean) => journal.facts.read(journalRows => journal.withPublisherInstallation(moon, (installation, policy) => {
      if (policy === undefined) throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
      const saved = readSaved(ref, journalRows, current, fund, policy, retainJournalPoint);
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
          observeAuthority(), physicalWords(database), read, scopedCurrent, maxResults, maxCaptureBytes,
          cost => fund.construction(BigInt(cost)), reserveCapture,
          reserveBody => physicalPayloadRead(rows, fund, retainCapturePoint ?? retainPoint,
            ([low, high]) => reserveBody(low, high)),
          (owner, view, index) => {
            try {
              if (usesInstalledResultAuthority && requiredResult !== undefined) {
                if (observeAccount === undefined || typeof runtime.clientAuthorizeNodeValuesInstalledResult !== 'function' ||
                    runtime.clientAuthorizeNodeValuesInstalledResult(policy.original, saved.original,
                      owner, view, observeAccount(), requiredResult) !== true || !scopedCurrent()) deny();
              }
              if (requiredResult !== undefined && !saved.supported) {
                throw Object.assign(new Error('ClientOperationUnavailable'), {code: 'ClientOperationUnavailable'});
              }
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
          captureReturned = true;
          return Object.freeze({kind: 'found' as const, value: observation.value});
        }
        throw new TypeError('InvalidClientNodeValuesStoredPublication');
      });
    }));
    // A snapshot can retain the whole Capture. Payload preparation can keep
    // just its original physical row after reserving that body on this Read.
    if ((retainPoint !== undefined && retainCapturePoint === undefined) || fund.withCaptureScratch === undefined) {
      return readScope(cost => fund.construction(BigInt(cost)));
    }
    const observed = fund.withCaptureScratch(reserveCapture => {
      try { return {kind: 'returned' as const, stored: readScope(reserveCapture)}; }
      catch (cause) {
        const error = cause as {code?: unknown; connectionUsable?: unknown} | undefined;
        if (captureReturned && error?.code === 'LocalSqliteStoreCommitOutcomeUnknown' &&
            error.connectionUsable === true) {
          return {kind: 'commit_unknown' as const, cause};
        }
        throw cause;
      }
    });
    if (observed.kind === 'commit_unknown') throw observed.cause;
    return observed.stored;
  }
  function observeStoredPublication<Value extends SynchronousRuntimeData>(ref: RunReference,
    authorizedCurrent: () => boolean, fund: SavedFunding,
    consume: (owner: object, view: object, index: object, read: ReadPhysical,
      current: () => boolean, saved: object) => Value,
    requiredResult?: string, payloadPreparation = false) {
    const retainJournal = requiredResult !== undefined || payloadPreparation;
    const physical = database.observePhysical();
    const publicationPoints = new Map<string, SavedReadPoint>();
    const journalPoints = new Map<string, SavedReadPoint>();
    const pointKey = (point: SavedReadPoint) => point.key.namespace + '\0' + point.key.key;
    const retainPublication = (point: SavedReadPoint) => {publicationPoints.set(pointKey(point), point);};
    let captureRetained = true;
    const retainDeliveryCapture = (point: SavedReadPoint) => {
      if (point.kind === 'present' && !publicationPoints.has(pointKey(point)) &&
          fund.tryRetainCapture?.(point.body.byteLength) !== true) {
        captureRetained = false;
      }
      if (captureRetained) retainPublication(point);
    };
    const stored = withPublicationScope<ReadRows, Value>(ref, authorizedCurrent, fund,
      use => database.store.read(use), (saved, owner, view, index, _rows, current, read) =>
        consume(owner, view, index, read, current, saved),
      retainPublication, requiredResult,
      retainJournal ? point => {journalPoints.set(pointKey(point), point);} : undefined,
      payloadPreparation ? retainDeliveryCapture : undefined);
    const assertCurrent = () => {
      if (authorizedCurrent() !== true || database.observePhysical() !== physical ||
          observeAuthority() !== authority) {
        throw Object.assign(new Error('RunStateAccessDenied'), {code: 'RunStateAccessDenied'});
      }
    };
    const changed = () => Object.assign(new Error('RunStateObservationChanged'),
      {code: 'RunStateObservationChanged'});
    function confirm<Result extends SynchronousRuntimeData>(rows: ReadRows, use: () => Result): Result {
      assertCurrent();
      if (!originalPointsMatch(rows, publicationPoints.values())) throw changed();
      const result = use();
      assertCurrent();
      return result;
    }
    function withCurrentJournal<Result extends SynchronousRuntimeData>(
      use: (journalCurrent: () => boolean) => Result,
    ): Result {
      assertCurrent();
      // Run status supplies its exact Journal guard through its own Write.
      // Description and payload delivery reacquire it after authorization.
      if (!retainJournal) return use(() => true);
      const outcome = journal.facts.read(rows => {
        if (!originalPointsMatch(rows, journalPoints.values())) return {kind: 'changed' as const};
        try { return {kind: 'current' as const, value: use(() => rows.matchExact([]))}; }
        catch (cause) { return {kind: 'publisher_failure' as const, cause}; }
      });
      if (outcome.kind === 'changed') throw changed();
      if (outcome.kind === 'publisher_failure') throw outcome.cause;
      return outcome.value;
    }
    function readCurrent<Result extends SynchronousRuntimeData>(
      use: (rows: ReadRows, assert: () => void) => Result,
    ): Result {
      return withCurrentJournal(() => database.store.read(rows => confirm(rows, () => use(rows, assertCurrent))));
    }
    return {
      stored,
      captureRetained,
      withCurrent<Result extends SynchronousRuntimeData>(use: () => Result): Result {
        return readCurrent(use);
      },
      readCurrent,
      writeCurrent<Result extends SynchronousRuntimeData>(
        use: (rows: WriteRows, assert: () => void) => Result,
        write: (use: (rows: WriteRows) => Result) => Result = use => database.store.write(use),
      ): Result {
        return withCurrentJournal(journalCurrent => write(rows => confirm(rows, () => use(rows, () => {
          if (!journalCurrent()) throw changed();
          assertCurrent();
        }))));
      },
    };
  }
  const liveDeliveries = new WeakSet<OriginalDelivery>();
  const livePayloads = new WeakMap<SelectedPayload, OriginalDelivery>();
  const preparedPayloadCurrent = new WeakMap<SelectedPayload, Readonly<{
    matches(ref: RunReference, current: () => boolean, fund: SavedFunding, operation: PayloadCurrent): boolean;
    observe(operation: PayloadCurrent): undefined;
    writeCurrent: ReturnType<typeof observeStoredPublication>['writeCurrent'];
  }>>();
  const terminalEntered = new WeakSet<SelectedPayload>();
  const unacknowledgedTerminal = new WeakMap<SelectedPayload, PhysicalTerminal>();
  function recordSuccessfulPayload(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
    authorizedCurrent: () => boolean, fund: SavedFunding, operation: PayloadCurrent,
    hold: PayloadIO['holdTerminalReadMetadata']): DeliveryReceipt {
    let original: PhysicalTerminal | undefined;
    let commitObserved = false;
    let commitUnknown = false;
    const write = <Value extends SynchronousRuntimeData>(use: (rows: WriteRows) => Value): Value => {
      try {
        const value = database.store.write(use);
        commitObserved = original !== undefined;
        return value;
      } catch (cause) {
        commitUnknown = (cause as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown';
        throw cause;
      }
    };
    try {
      const prepared = preparedPayloadCurrent.get(payload);
      const stageOriginal = runtime.clientStageNodeValuesSdkSuccessFromOriginal;
      if (prepared?.matches(ref, authorizedCurrent, fund, operation) && typeof stageOriginal === 'function') {
        let entered = false;
        try {
          const terminal = prepared.writeCurrent((rows, assert) => journal.withPublisherInstallation(moon, () => {
            entered = true;
            const current = () => {assert(); return rows.matchExact([]);};
            original = selectedTerminal(checked(stageOriginal(delivery, payload.original, operation.account(),
              operation.attemptId, operation.observedAt, physicalPayloadRead(rows, fund),
              physicalTerminalWrite(rows), current, bytes => hold(bytes, true))));
            return original;
          }), write);
          const {receiptCid, receiptWire} = terminal;
          return Object.freeze({receiptCid, receiptWire});
        } catch (cause) {
          // Once entered the original terminal is the only candidate. A lost
          // COMMIT reply or refusal cannot replay a second terminal Write.
          if (entered || (cause as {code?: unknown} | undefined)?.code !== 'RunStateObservationChanged') throw cause;
        }
      }
      const stored = withPublicationScope<WriteRows, PhysicalTerminal>(ref, authorizedCurrent, fund, write,
        (saved, owner, view, _, rows, current) => {
          original = selectedTerminal(checked(runtime.clientStageNodeValuesSdkSuccess(delivery, payload.original,
            saved, operation.account(), owner, view, operation.attemptId, operation.observedAt, operation.maxResults,
            physicalPayloadRead(rows, fund), physicalTerminalWrite(rows, hold), current)));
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
    async publishCompleted(operation: Omit<PublisherOperation, 'request' | 'attempt' | 'control'> & Readonly<{
      execution: Execution; control: FullPublicationControl; resource: unknown;
      bindStorage: BindPayloadStorage; now(): string; signal?: AbortSignal;
      retainPublisher(publisher: Readonly<{confirmCommittedOriginal(ref: RunReference): string | undefined}>): void;
    }>) {
      const {execution, control, signal, resource, bindStorage, now} = operation;
      const inventory = execution.publicationInventory?.occurrences;
      const preflight = execution.publicationPreflight as OriginalPreflight | undefined;
      const plan = preflight?.plan as CapturedPlan | undefined;
      if (execution.status !== 'host-tasks-completed' || inventory === undefined || plan === undefined ||
          inventory.length === 0 || inventory.length !== plan.results.length ||
          inventory.length !== execution.resultInventory.length || inventory.length !== preflight!.definitions.length ||
          inventory.some((occurrence, index) => occurrence.definitionContract !== preflight!.definitions[index])) {
        throw new TypeError('InvalidClientNodeValuesCompletedPublication');
      }
      signal?.throwIfAborted();
      const limits = plan.contractLimits;
      const definitions = preflight!.definitions.map(capturedContract);
      const {request, attempt} = preflight!;
      const publisher = installation.publisher({...operation, request, attempt});
      operation.retainPublisher(publisher);
      const exported = [];
      for (const [index, result] of plan.results.entries()) {
        const selected = await execution.retainPublicationResult(index, {...result,
          runDefinition: plan.runDefinition, invocation: plan.invocation, outputLimits: plan.outputLimits,
          contractLimits: limits}, async (host, output) => {
          const retained = await publisher.sealResult({host, output, definition: plan.runDefinition,
            invocation: plan.invocation, retention: result.retention, limits,
            maxBytes: plan.outputLimits.maxWireBytes, bindStorage, signal});
          return {retained, binding: control.inspectNodeValuesSealedBinding(retained.binding, limits)};
        }, signal, resource);
        exported.push({retained: selected.retained, schema: selected.orderedRows.resultSchemaWire,
          publication: Object.freeze({snapshot: selected.publication.snapshot,
            artifact: capturedContract(selected.publication.artifact),
            derivation: capturedContract(selected.publication.derivation),
            ordering: capturedContract(selected.publication.ordering),
            durableBinding: capturedContract(selected.publication.durableBinding)})});
      }
      signal?.throwIfAborted();
      const evidence = await captureCompletedEffectFreePublicationEvidence({...plan, definitions, control, signal},
        exported, resource);
      let failure: Readonly<{cause: unknown}> | undefined;
      try {
        signal?.throwIfAborted();
        const index = control.issuePublicIndexEntry({...evidence, request, attempt}, now(), limits);
        const commit = await publisher.commit(evidence, index, exported.map(value => value.retained),
          exported.map(value => value.schema), limits);
        return Object.freeze({index, commit});
      } catch (cause) {
        failure = {cause};
        throw cause;
      } finally {
        try {control.retireCapturedComputation(evidence.capturedRun);}
        catch (cleanup) {
          const primary = failure === undefined ? cleanup : failure.cause;
          let pending = true;
          const cleanupHandle = Object.freeze({status: () => Object.freeze({pending}), retry() {
            if (pending) control.retireCapturedComputation(evidence.capturedRun);
            pending = false;
            return Object.freeze({pending});
          }});
          throw Object.assign(new Error('CompletedRunCaptureRetirementFailed', {cause: primary}), {
            code: 'CompletedRunCaptureRetirementFailed', primaryFailure: primary,
            cleanupError: cleanup, cleanupPending: true, cleanupHandle,
          });
        }
      }
    },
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
      const enteredOutputs = new WeakSet<object>();
      return Object.freeze({
        check,
        async sealResult({host, output, definition, invocation, retention, limits, maxBytes,
          bindStorage, signal}: ResultPayload) {
          signal?.throwIfAborted();
          assertCurrent();
          if (commitEntered || enteredOutputs.has(output) ||
              typeof runtime.clientPrepareNodeValuesResultPayload !== 'function') {
            throw new TypeError('ClientNodeValuesResultPayloadUnavailable');
          }
          const material = 'sha256:' + createHash('sha256').update(randomBytes(32)).digest('hex');
          let initial: Parameters<BindPayloadStorage>[1] | undefined;
          const selected = control.withNodeValuesPublisherOriginals(request, attempt, undefined,
            (originalRequest, originalAttempt) => control.withNodeResultPayloadOriginals(definition,
              invocation, retention, (originalDefinition, originalInvocation, originalRetention) => {
                const value = checked(runtime.clientPrepareNodeValuesResultPayload(host, output, port,
                  originalRequest, originalAttempt, originalDefinition, originalInvocation, originalRetention,
                  authority, material, maxBytes, (key, body, bytes, bodyLimit, fileName, digest, namespace) => {
                    if (initial !== undefined || key !== material || namespace !== 'publication_payload') return false;
                    initial = {material, body, bytes, bodyLimit, fileName, digest, namespace};
                    return true;
                  }));
                if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
                  throw new TypeError('InvalidClientNodeValuesResultPayload');
                }
                return value as object & Readonly<{then?: never}>;
              }));
          if (initial === undefined) throw new TypeError('InvalidClientNodeValuesResultPayload');
          signal?.throwIfAborted();
          assertCurrent();
          enteredOutputs.add(output);
          const payload = bindStorage(selected, initial);
          payload.saveIntent();
          payload.reserveCapacity();
          payload.saveReserved();
          payload.startWriting();
          const file = payload.allocate().acquireFile();
          while (!file.copyNext()) { /* Stream under the same synchronous file and export loan. */ }
          const sealed = await file.seal(limits);
          signal?.throwIfAborted();
          assertCurrent();
          return sealed;
        },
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
    resultAuthorization(authorization: ReturnType<typeof createLocalReadAuthorizations>) {
      if (!usesInstalledResultAuthority) return authorization;
      // The initial gate protects entry to the Journal and publication read.
      // The same physical publication scope proves the requested Result and
      // evaluates its independent Account role before returning or staging it.
      return Object.freeze({...authorization,
        result(facts: Parameters<typeof authorization.runImmediate>[0]) {
          return Promise.resolve(authorization.runImmediate(facts) === true);
        },
        resultCurrent(facts: Parameters<typeof authorization.runImmediate>[0]) {
          return authorization.runImmediate(facts) === true;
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
      consume: (owner: object, view: object, index: object, read: ReadPhysical,
        current: () => boolean, saved: object) => Value) {
      const {stored, withCurrent} = observeStoredPublication(ref, authorizedCurrent, fund, consume);
      return Object.freeze({stored, withCurrent});
    },
    readResultDescriptionOriginals(ref: RunReference, authorizedCurrent: () => boolean, fund: SavedFunding,
      operation: Readonly<{resultName: string; maxResults: number; control: PublicationControl}>) {
      const {stored, withCurrent, readCurrent, writeCurrent} = observeStoredPublication(ref, authorizedCurrent, fund,
        (owner, view, _index, read, current) => operation.control.inspectNodeValuesResultDescriptionOriginals(checked(
          runtime.clientReadNodeValuesResultDescriptionOriginals(owner, view, operation.resultName, operation.maxResults,
            read, current))), operation.resultName);
      let confirmed: ReturnType<typeof selectManifestReadConsumption> | undefined;
      return Object.freeze({stored, withCurrent,
        manifestReadCurrent(): boolean {
          return confirmed !== undefined && readCurrent(confirmed.observed);
        },
        consumeManifestRead(grant: PublicationContract, attemptId: string, maximumUses: number): undefined {
          if (stored.kind !== 'found') {
            throw Object.assign(new Error('ResultDescriptionUnavailable'), {code: 'ResultDescriptionUnavailable'});
          }
          const consumption = selectManifestReadConsumption(grant, attemptId, maximumUses, bytes => {
            if (fund.body(encodeJournalWord64(bytes, 'i64')) !== true) {
              throw new RangeError('DeliveryStorageReadCapacityExceeded');
            }
          });
          try { writeCurrent(consumption.write); }
          catch (primary) {
            if ((primary as {code?: unknown} | undefined)?.code !== 'LocalSqliteStoreCommitOutcomeUnknown') {
              throw primary;
            }
            let observed = false;
            try { observed = readCurrent(consumption.observed); }
            catch { /* Keep the original uncertain COMMIT. */ }
            if (!observed) throw primary;
          }
          confirmed = consumption;
          return undefined;
        },
        sampleClock(now: () => string): string {
          if (stored.kind !== 'found') {
            throw Object.assign(new Error('ResultDescriptionUnavailable'), {code: 'ResultDescriptionUnavailable'});
          }
          const clockCid = operation.control.resultRetentionClockContractCid(stored.value.retention);
          return writeCurrent((rows, assertCurrent) => {
            const namespace = 'trusted_clock';
            const key = {namespace, key: clockCid};
            const prior = bindDeliveryStorageRead(rows, fund.body)(namespace, clockCid, [64, 0]);
            const observedAt = now();
            const previous = prior === undefined ? undefined :
              new TextDecoder('utf-8', {fatal: true}).decode(prior.body);
            if (!operation.control.trustedClockNotBefore(previous, observedAt)) {
              throw Object.assign(new Error('InvalidResultAccessClock'), {code: 'InvalidResultAccessClock'});
            }
            assertCurrent();
            if (previous === observedAt) return observedAt;
            const body = Buffer.from(observedAt, 'utf8');
            if (prior === undefined) rows.insert(key, body);
            else rows.compareExchange(key, journalNonnegativeI64(prior.revision), body);
            return observedAt;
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
        }, undefined, operation.resultName);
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
          }, undefined, operation.resultName);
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
      const {stored, readCurrent, writeCurrent, captureRetained} = observeStoredPublication(ref, authorizedCurrent, fund,
        (owner, view, _, read, current, saved) => {
          const tuple = checked(runtime.clientPrepareNodeValuesSdkPayload(delivery, saved, operation.account(), owner, view,
            operation.attemptId, operation.observedAt, operation.maxResults, operation.maxRowBytes,
            operation.inputChunkBytes, read, current, operation.prepareCodecs, operation.serializer));
          const observe = runtimeField(tuple, 7) as ObservePreparedPayload;
          if (typeof observe !== 'function') throw new TypeError('InvalidClientNodeValuesSdkPayload');
          return Object.freeze({payload: selectedPayload(tuple), observe});
        }, undefined, true);
      if (stored.kind !== 'found') return stored;
      const {payload, observe} = stored.value;
      livePayloads.set(payload, delivery);
      if (captureRetained) {
        // The observation belongs to this one prepared delivery. The Stores
        // and the output operation are re-opened for every authorization.
        preparedPayloadCurrent.set(payload, {
          matches(nextRef, nextCurrent, nextFund, next) {
            return nextRef === ref && nextCurrent === authorizedCurrent && nextFund === fund &&
              next.attemptId === operation.attemptId && next.maxResults === operation.maxResults;
          },
          observe(next) {
            return readCurrent((rows, assertCurrent) => {
              const current = () => {assertCurrent(); return rows.matchExact([]);};
              if (checked(observe(next.account(), next.attemptId, next.observedAt,
                  physicalPayloadRead(rows, fund), current)) !== undefined) {
                throw new TypeError('InvalidClientNodeValuesDeliveryObservation');
              }
              return undefined;
            });
          },
          writeCurrent,
        });
      }
      return Object.freeze({kind: 'found' as const, value: payload});
    },
    observePayloadCurrent(ref: RunReference, delivery: OriginalDelivery, payload: SelectedPayload,
      authorizedCurrent: () => boolean, fund: SavedFunding, operation: PayloadCurrent) {
      if (livePayloads.get(payload) !== delivery || typeof runtime.clientObserveNodeValuesSdkPayloadCurrent !== 'function') {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      const prepared = preparedPayloadCurrent.get(payload);
      if (prepared?.matches(ref, authorizedCurrent, fund, operation)) {
        try {
          prepared.observe(operation);
          return Object.freeze({kind: 'found' as const, value: undefined});
        } catch (cause) {
          if ((cause as {code?: unknown} | undefined)?.code !== 'RunStateObservationChanged') throw cause;
          preparedPayloadCurrent.delete(payload);
        }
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
        io.finishReadFunding();
        return undefined;
      };
      async function offer(chunk: Uint8Array, eof: boolean) {
        current();
        steps.grow(chunk.length, io.fundFrame);
        const framed = steps.frame(chunk, eof);
        for (const row of framed.rows) await io.fundRow(row);
        current();
        const output = framed.encode();
        if (output.byteLength !== 0) {
          const extent = BigInt(output.byteLength);
          offered = {kind: 'not-invoked'};
          observe(await io.authorize('write', confirmed, confirmed + extent));
          if (io.fundOffer(extent) !== true) throw new RangeError('DeliveryStorageReadCapacityExceeded');
          const detached = Buffer.from(output);
          try {
            await writeResultDeliverySink(io.sink, detached, io.signal);
            offered = {kind: 'invoked', confirmed: output.byteLength};
            io.finishReadFunding();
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
        let closeFailure: unknown;
        try { readerClosed = await reader.close() === true; }
        catch (cause) { closeFailure = cause; }
        if (!readerClosed) {
          throw Object.assign(new Error('PublicationStoreCleanupPending', {
            cause: readerFailure === undefined ? closeFailure : readerFailure.cause,
          }), {code: 'PublicationStoreCleanupPending', cleanupPending: true, cleanupHandle: Object.freeze({
            status: reader.status,
            async retry() { await reader.close(); return reader.status(); },
          })});
        }
        if (readerFailure !== undefined) throw readerFailure.cause;
        await offer(new Uint8Array(), true);
        observe(await io.authorize('finish', confirmed));
        await finishResultDeliverySink(io.sink, io.signal);
        const returned = await io.authorize('receipt', confirmed);
        current();
        terminalAttempted = true;
        const receipt = recordSuccessfulPayload(ref, delivery, payload, authorizedCurrent, fund, returned,
          io.holdTerminalReadMetadata);
        preparedPayloadCurrent.delete(payload);
        return receipt;
      } catch (cause) {
        preparedPayloadCurrent.delete(payload);
        if (terminalAttempted &&
            (cause as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown') {
          // The original successor is held separately before SQLite commit.
          // Its transient reads have returned, even though COMMIT's reply did not.
          try { io.finishReadFunding(); }
          catch { /* Preserve the original uncertain COMMIT for the caller. */ }
        }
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
    observeRequestCancellationTerminal(run: object, journalCurrent: () => boolean, fund: SavedFunding): boolean {
      if (typeof runtime.clientObserveNodeValuesRequestCancellationPublication !== 'function') {
        throw new TypeError('ClientNodeValuesRequestCancellationPublicationUnavailable');
      }
      const physical = database.observePhysical();
      return journal.withPublisherInstallation(moon, installation => database.store.read(rows => {
        const current = () => journalCurrent() === true && rows.matchExact([]) &&
          database.observePhysical() === physical && observeAuthority() === authority;
        const observed = checked(runtime.clientObserveNodeValuesRequestCancellationPublication(
          run, installation, original, namespace, observeAuthority(), physicalWords(database),
          physicalPayloadRead(rows, fund), current));
        if (typeof observed !== 'boolean' || !current()) {
          throw new TypeError('InvalidClientNodeValuesRequestCancellationPublication');
        }
        return observed;
      }));
    },
    matchesRun(request: object, retainedRequestCid: string, retainedBinding: string) {
      return journal.withPublisherInstallation(moon, installation =>
        runtime.clientNodeLocalPublicationStoreMatchesRun(original, installation, request, retainedRequestCid,
          retainedBinding, observeAuthority(), physicalWords(database)) === true);
    },
  });
  return installation;
}
