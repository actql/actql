import type {RetainPublicationPayload, StagePublicationPayload,
  retainCompletedResultPublicationPayload} from '../host-common/durable-result-payload.mjs';
import {bindNodeValuesPublicationCommit} from './client-values-publication-commit.mjs';
import type {SealedNodeValuesPayload} from './client-values-payload-storage.mjs';
import type {NodeValuesPublicationEvidence} from '../host-common/runtime-publication-validation-control.mjs';
import {captureCompletedEffectFreePublicationEvidence, type publishCompletedEffectFreeRun}
  from '../host-common/completed-run-publication.mjs';
import type {prepareCompletedEffectFreeRunPublication} from '../host-common/run-publication-preflight.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {encodeJournalWord64} from '../host-common/runtime-result-delivery-control.mjs';
import type {NodeSqliteRecordLoan} from '../host-common/sqlite-transaction.mjs';
import {bindJournalSavedRunRead, type JournalPointRuntime, type PublicationRead,
  type SavedReadSelection} from './client-saved-run-original.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {SinkWriteProgress, SinkWriteReport} from '../host-common/result-delivery.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {AcceptedNodeValuesFirstWrite} from './client-values-first-write.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {SelectedNodeJournalInstallation} from './client-values-journal-adoption.mjs';
import type {NodeValuesJournal, ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {NodeValuesPublicationDatabase} from './ordinary-values-journal-adoption.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';
import type {runInstalledStrategy} from '../host-common/strategy.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';

export class RunObservationRefusal extends Error {
  readonly code: 'RunStateAccessDenied' | 'RunStateObservationChanged';
  readonly kind: 'denied' | 'changed';

  constructor(kind: 'denied' | 'changed') {
    const code = kind === 'denied' ? 'RunStateAccessDenied' : 'RunStateObservationChanged';
    super(code);
    this.code = code;
    this.kind = kind;
  }
}

type Database = NodeValuesPublicationDatabase;
type SavedAttempt = Readonly<{
  resultName: string; principal: string; purpose: string; attemptId: string;
}>;
type DeliveryReceipt = Readonly<{receiptCid: string; receiptWire: string}>;

type NodeSavedPayloadInput = Parameters<PayloadReader['start']>[0];
type NodeSavedResultIO = Readonly<{
  open(payload: NodeSavedPayloadInput): SavedPayloadTransfer;
  prepare(payloadBytes: bigint, rows: bigint, schema: string, fields: readonly string[]): number;
  retain(serializer: unknown): void;
  releaseOutput(): void;
  fundOutput(size: number): void;
  write(bytes: Uint8Array): Promise<SinkWriteReport>;
  writeFailed(report: SinkWriteReport, progress: SinkWriteProgress): unknown;
  finish(): Promise<void>;
  cancelled(): boolean;
  cancelledError(): unknown;
  cleanupError(primary: unknown, cleanup: unknown, retry?: () => Promise<boolean>): unknown;
}>;
type PayloadReader = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['preparePayloadReader']>;
type SavedPayloadTransfer = Readonly<{
  receive(offer: (input: Uint8Array) => Promise<Readonly<{cause: unknown}> | undefined>): Promise<void>;
  close(): Promise<void>;
  fundFrame(units: number): boolean;
  fundRows(rows: readonly string[]): void;
  checkCancellation(): void;
}>;
type StoredPublication<Value> = Readonly<{kind: 'found'; value: Value}> | Readonly<{kind: 'not_found'}>;
type Journal = Pick<NodeValuesJournal, 'withPublisherInstallation' | 'publisherInstallation' | 'scopedFacts'>;
type PublicationControl = Pick<ReturnType<typeof runtimeCore>['publicationControl'],
  'withNodeValuesPublisherOriginals' | 'withNodeValuesCommitValidation' | 'withNodeResultPayloadOriginals' |
  'withNodeContentGenerationOriginal'>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Stage = 'request' | 'commit' | 'return_committed';
type RunReference = Parameters<ReturnType<typeof bindNodeValuesPublicationCommit>['confirmCommittedOriginal']>[0];
type SavedRunRead = ReturnType<typeof bindJournalSavedRunRead>;
type SavedFunding = Parameters<SavedRunRead>[3];
declare const retainedPublication: unique symbol;
type RetainedPublication = Readonly<{[retainedPublication]: true}>;
type PublisherFacts = Readonly<{
  stage: string; namespaceId: string; authorityScopeCid: string; runDefinitionCid: string;
  requestCid: string; indexCid?: string;
}>;
type PublisherContext = Readonly<{
  request: object;
  attempt: object;
  principal: string;
  connection: string;
  control: PublicationControl;
  current(): boolean;
  authorize(facts: PublisherFacts): boolean;
}>;
type PublisherOperation = PublisherContext & Readonly<{
  accepted: object;
  publicationAccount?: Readonly<{check(): boolean; refusedBeforeCommit(): boolean}>;
}>;
type ResumedEffectPublicationAccess = Readonly<{
  journal: Readonly<{current(): boolean; fund_body: SavedFunding['body']; fund_run: SavedFunding['run']; fund_nested: SavedFunding['nested']}>;
  fund_construction: SavedFunding['construction'];
  principal: string; connection: string;
}>;
type ResumedEffectPayload = Pick<SealedNodeValuesPayload, 'binding' | 'point' | 'row'> &
  Readonly<{physical: Pick<SealedNodeValuesPayload['physical'], 'size' | 'assertCurrent'>}>;
type ResumedEffectPayloadOriginal = Pick<ResumedEffectPayload, 'binding'> & Readonly<{
  row: ResumedEffectPayload['row'] & Readonly<{key: string}>;
  physical: Readonly<{directory_name: string; directory: Readonly<{device: bigint; inode: bigint}>;
    file_name: string; file: Readonly<{device: bigint; inode: bigint; size: bigint}>}>;
}>;
type BindResumedEffectPayload = (original: ResumedEffectPayloadOriginal) => ResumedEffectPayload;
type PublisherAdmission<Original> = (original: Original, store: object, request: object, attempt: object,
  principal: string, connection: string, account: () => unknown, current: () => boolean,
  authorize: (stage: string, namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
    requestCid: string, indexCid?: string) => boolean) => unknown;
type BindPayloadStorage = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['bindPayloadStorage']>;
type PayloadRequestArguments = [
  output: object, publisher: object, request: object, attempt: object,
  definition: object, invocation: object, retention: object, authority: string,
  material: string, maxBytes: number,
  accept: (material: string, body: Uint8Array, bytes: number, bodyLimit: number,
    fileName: string, digest: string, namespace: string) => boolean,
];
type ResultPayloadSource = Readonly<{host: object}> | Readonly<{infer: object}> |
  Readonly<{selection: object; generation: object}>;
type ResultPayload = Readonly<{
  source: ResultPayloadSource;
  output: object;
  definition: object;
  invocation: object;
  retention: object;
  maxBytes: number;
  limits: WireLimits;
  bindStorage: BindPayloadStorage;
  signal?: AbortSignal;
}>;
type StagingRequest = Readonly<{
  publisher: object; request: object; attempt: object; definition: object; invocation: object;
  ledger_device: bigint; ledger_inode: bigint; max_bytes: number; can_begin(): boolean; current(): undefined;
}>;
type OpenResultStage = (input: ResultPayload, advance: () => Promise<boolean>) =>
  Promise<Readonly<{seal(): Promise<SealedNodeValuesPayload>; withdraw(cause: unknown): Promise<never>}>>;
type EffectSourcePayload = Readonly<{
  source: unknown; artifact: unknown; inputs: unknown; memberIndex: number;
  stream: unknown; receipt: unknown; limits: unknown;
  maxBytes: number; maxRecordBytes: number; bindStorage: BindPayloadStorage; signal?: AbortSignal;
}>;
type EffectDependencyPayload = Pick<EffectSourcePayload, 'artifact' | 'inputs' | 'stream' | 'receipt' |
  'limits' | 'maxBytes' | 'bindStorage' | 'signal'> & Readonly<{localResult: number}>;
type CaptureEvidence = typeof captureCompletedEffectFreePublicationEvidence;
type CapturedPlan = Omit<Parameters<CaptureEvidence>[0], 'definitions' | 'control' | 'signal'> &
  Readonly<{outputLimits: Readonly<{maxWireBytes: number}>}>;
type CompletedPayloadOptions<Original extends object> = Readonly<{
  execution: Execution<Original>;
  resultSource(original: Original): ResultPayloadSource;
  bindStorage: BindPayloadStorage;
  resource: unknown;
  signal?: AbortSignal;
}>;
type OriginalPreflight = ReturnType<typeof prepareCompletedEffectFreeRunPublication>;
type StrategyExecution = Awaited<ReturnType<typeof runInstalledStrategy>>;
type RetainResult = StrategyExecution['retainPublicationResult'];
type Execution<Original extends object> = Pick<StrategyExecution,
  'status' | 'resultInventory' | 'publicationPreflight'> & Readonly<{
  publicationInventory?: Readonly<{occurrences: readonly Readonly<{definitionContract: unknown}>[]}>;
  retainPublicationResult<Retained extends object>(result: Parameters<RetainResult>[0],
    publication: Parameters<RetainResult>[1],
    retain: (source: Original, ...args: Parameters<RetainPublicationPayload<Retained>>) =>
      ReturnType<RetainPublicationPayload<Retained>>, signal?: AbortSignal, resource?: unknown,
    stage?: StagePublicationPayload<Original, Retained>):
    ReturnType<typeof retainCompletedResultPublicationPayload<Retained>>;
}>;
export type CompleteNodeValuesPublication = (
  plan: Omit<Parameters<typeof publishCompletedEffectFreeRun>[0], 'execution' | 'store' | 'control' | 'signal'>,
  execution: Execution<ResultPayloadSource>, signal?: AbortSignal,
) => Promise<unknown>;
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
  clientCommitNodeResumedEffectPublication(draft: object, opened: object, receipts: object, store: object,
    schemas: readonly string[], scoped: ScopedFacts, bindPayload: BindResumedEffectPayload, clock: () => bigint,
    limits: Readonly<{wire_bytes: number; nodes: number; depth: number}>,
    physical: Database['store'], access: ResumedEffectPublicationAccess & Readonly<{policy: object; account(): unknown}>): unknown;
  clientCommitNodeDirectEffectPublication(draft: object, prepared: object, receipts: object, store: object,
    schemas: readonly string[], bindPayload: BindResumedEffectPayload,
    limits: Readonly<{wire_bytes: number; nodes: number; depth: number}>,
    physical: Database['store'], access: ResumedEffectPublicationAccess & Readonly<{policy: object; account(): unknown}>): unknown;
  clientCommitNodeRecordedEffectPublication: Runtime['clientCommitNodeResumedEffectPublication'];
  clientNodePublicationWriteError(issue: unknown): unknown;
  clientSelectNodeStoredPublicationObservation(unscoped: boolean, current: () => boolean,
    denied: () => RunObservationRefusal, changed: () => RunObservationRefusal): unknown;
  clientWithNodeStoredPublicationCurrent(selected: RetainedPublication,
    borrow: (visit: (loan: NodeSqliteRecordLoan, use: (current: () => void) => void) => void) => void): unknown;
  clientSelectNodeLocalPublicationStore(installation: SelectedNodeJournalInstallation,
    namespace: string, authority: string, observedAuthority: string, words: readonly number[]): unknown;
  clientNodeLocalPublicationStoreMatchesRun(original: object, installation: SelectedNodeJournalInstallation,
    request: object, retainedRequestCid: string, retainedBinding: string, observedAuthority: string,
    words: readonly number[]): boolean;
  clientNodeValuesPublicationOriginal(first: AcceptedNodeValuesFirstWrite): object;
  clientInstallNodeValuesPublisher: PublisherAdmission<object>;
  clientInstallNodeEffectCapturePublisher: PublisherAdmission<object>;
  clientCheckNodeValuesPublication(publisher: object, request: object, attempt: object, authority: string,
    stage: Stage, index?: object): unknown;
  clientNodeResultPayloadGeneration(): string;
  clientPrepareNodeValuesResultPayload(host: object, ...args: PayloadRequestArguments): unknown;
  clientPrepareNodeInferResultPayload(original: object, ...args: PayloadRequestArguments): unknown;
  clientPrepareNodeSerializedResultPayload(selection: object, generation: object, ...args: PayloadRequestArguments): unknown;
  clientBeginNodeValuesResultStaging(store: object, host: object, output: object, request: StagingRequest): unknown;
  clientBeginNodeInferResultStaging(store: object, infer: object, output: object, request: StagingRequest): unknown;
  clientBeginNodeSerialResultStaging(store: object, selection: object, generation: object,
    output: object, request: StagingRequest): unknown;
  clientPromoteNodeStagedResult(stage: object, definition: object, invocation: object,
    retention: object, depth: number, accept: PayloadRequestArguments[10]): unknown;
  clientPrepareNodeEffectSourcePayload(capture: object, publisher: object,
    request: object, attempt: object, authority: string, inputs: unknown, memberIndex: number,
    artifact: unknown, source: unknown, stream: unknown, receipt: unknown, limits: unknown,
    maxBytes: number, maxRecordBytes: number,
    accept: (key: string, body: Uint8Array, bytes: number, bodyLimit: number, fileName: string,
      digest: string, namespace: string, custodyNamespace: string, custody: Uint8Array) => boolean): unknown;
  clientPrepareNodeEffectDependencyPayload(capture: object, publisher: object,
    request: object, attempt: object, authority: string, inputs: unknown, localResult: number,
    artifact: unknown, stream: unknown, receipt: unknown, limits: unknown, maxBytes: number,
    accept: (key: string, body: Uint8Array, bytes: number, bodyLimit: number, fileName: string,
      digest: string, namespace: string) => boolean): unknown;
  clientWithNodeValuesStoredPublication(saved: object, installation: SelectedNodeJournalInstallation,
    store: object, namespace: string, observedAuthority: string, words: readonly number[],
    read: PublicationRead, current: () => boolean, maxResults: number, maxCaptureBytes: number,
    reserve: (cost: number) => boolean, reserveCapture: (cost: number) => boolean,
    consume: (owner: object, view: object, index: object) => boolean): unknown;
  clientObserveNodeValuesRequestCancellationPublication(run: object, installation: SelectedNodeJournalInstallation,
    store: object, namespace: string, observedAuthority: string, words: readonly number[],
    read: PublicationRead, current: () => boolean): unknown;
  clientReadNodeValuesSdkResultDescription(store: object, journal: ScopedFacts,
    installedNamespace: string, installedAuthority: string, currentAuthority: () => string,
    namespace: string, scope: string, definition: string, resultName: string, principal: string, purpose: string,
    attemptId: string, format: string, readPolicy: () => unknown, observeAccount: () => unknown,
    fundBody: SavedFunding['body'], fundSubmission: SavedFunding['submission'], fundRun: SavedFunding['run'],
    fundConstruction: SavedFunding['construction'], fundNested: SavedFunding['nested'], cancelled: () => boolean,
    cancelCause: () => unknown, now: () => string, maximumBytes: bigint, contractWireBytes: number, contractNodes: number,
    contractDepth: number, replyWireBytes: number, replyNodes: number, replyDepth: number): unknown;
  clientDriveNodeSavedResult(store: object, journal: ScopedFacts,
    namespace: string, scope: string, definition: string, resultName: string, principal: string, purpose: string,
    attemptId: string, format: string, policy: object, observeAccount: () => unknown,
    maxRowBytes: number, maxChunkBytes: number, maxBytes: bigint,
    maxReservations: bigint, fundBody: SavedFunding['body'], fundSubmission: SavedFunding['submission'],
    fundRun: SavedFunding['run'], fundConstruction: SavedFunding['construction'], fundNested: SavedFunding['nested'],
    io: NodeSavedResultIO, now: () => string):
    Promise<Readonly<{receipt: DeliveryReceipt}> | Readonly<{cause: unknown}>>;
  clientReadNodeValuesSdkDeliveryAttempt(store: object, journal: ScopedFacts,
    namespace: string, scope: string, definition: string, resultName: string, principal: string, purpose: string,
    attemptId: string, policy: object, observeAccount: () => unknown,
    fundBody: SavedFunding['body'], fundSubmission: SavedFunding['submission'], fundRun: SavedFunding['run'],
    fundConstruction: SavedFunding['construction'], fundNested: SavedFunding['nested'],
    cancelled: () => boolean, now: () => string): unknown;
}> & JournalPointRuntime;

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
  accounts: Readonly<{adopted(): unknown; current(): unknown}>, savedAuthorityInScope: () => string,
  selectResultReadPolicy?: (policy: object) => object,
) {
  const runtime = moon as Runtime;
  const {adopted: publisherAccount, current: observeAccount} = accounts;
  if (typeof runtime?.clientSelectNodeLocalPublicationStore !== 'function' ||
      typeof runtime.clientNodeLocalPublicationStoreMatchesRun !== 'function') {
    throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
  }
  const journalInstallation = journal.publisherInstallation(moon);
  const installedReadPolicy = journalInstallation.policy?.original;
  const deliveryReadPolicy = installedReadPolicy === undefined ? undefined
    : selectResultReadPolicy === undefined ? installedReadPolicy : selectResultReadPolicy(installedReadPolicy);
  const scopedJournal = journal.scopedFacts;
  const originalPhysicalWords = physicalWords(database);
  const {original, usesInstalledResultAuthority} = journal.withPublisherInstallation(moon, (installation, policy) => {
    if (policy === undefined) throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
    const selected = checked(runtime.clientSelectNodeLocalPublicationStore(installation, namespace, authority,
      observeAuthority(), originalPhysicalWords));
    if (typeof selected !== 'object' || selected === null) {
      throw new TypeError('ClientNodeValuesPublicationInstallationUnavailable');
    }
    return Object.freeze({original: selected as object & Readonly<{then?: never}>,
      usesInstalledResultAuthority: !policy.namedResultAuthority});
  });
  function withScopedPublication<Value extends SynchronousRuntimeData>(use: () => Value): Value {
    const value = database.store.withTransactionCurrent(use);
    database.observePhysical();
    return value;
  }
  function observeStoredPublication<Value extends SynchronousRuntimeData>(ref: RunReference,
    authorizedCurrent: () => boolean, fund: SavedFunding,
    consume: (owner: object, view: object, index: object, read: PublicationRead,
      current: () => boolean, saved: object, store: object) => Value,
    authorityInScope?: () => string) {
    if (typeof runtime.clientWithNodeValuesStoredPublication !== 'function') {
      throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
    }
    const physical = authorityInScope === undefined ? database.observePhysical() : undefined;
    const selectedAuthority = authorityInScope?.();
    const current = () => ref.namespaceId === namespace && authorizedCurrent() === true &&
      (authorityInScope === undefined
        ? database.observePhysical() === physical && observeAuthority() === authority
        : selectedAuthority === authority);
    if (!current()) throw new TypeError('Publication Store original changed');
    const observation = runtime.clientSelectNodeStoredPublicationObservation(authorityInScope === undefined,
      () => authorizedCurrent() === true && (authorityInScope === undefined
        ? database.observePhysical() === physical && observeAuthority() === authority
        : authorityInScope() === authority),
      () => new RunObservationRefusal('denied'), () => new RunObservationRefusal('changed'));
    const selected = runtimeField(observation, 0) as RetainedPublication;
    const selection = runtimeField(observation, 1) as SavedReadSelection;
    const readPublication: Database['store']['read'] = (use, commitLost) => authorityInScope === undefined ?
      database.store.readCurrent(use, commitLost) : withScopedPublication(() => database.store.readCurrent(use, commitLost));
    const readSaved = bindJournalSavedRunRead(moon);
    const useInstallation = (installation: typeof journalInstallation.installation, policy: typeof journalInstallation.policy) => {
      if (policy === undefined) throw new TypeError('ClientNodeValuesStoredPublicationUnavailable');
      return readPublication<StoredPublication<Value>>(rows => {
        const saved = readSaved(ref, rows, current, fund, policy);
        const read = runtime.clientBindNodePublicationRead(rows.recordLoan(), fund.body, selection);
        const scopedCurrent = () => {
          if (authorityInScope === undefined) rows.matchExact([]);
          return current();
        };
        const reserve = (cost: number) => fund.construction(BigInt(cost));
        let observed: Readonly<{value: Value}> | undefined;
        let failure: Readonly<{cause: unknown}> | undefined;
        const raw = runtime.clientWithNodeValuesStoredPublication(saved.original, installation, original, namespace,
          selectedAuthority ?? observeAuthority(),
          authorityInScope === undefined ? physicalWords(database) : originalPhysicalWords,
          read, scopedCurrent, maxResults, maxCaptureBytes, reserve, reserve,
          (owner, view, index) => {
            try {
              observed = {value: consume(owner, view, index, read, scopedCurrent, saved.original, original)};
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
        if (disposition === 1 && observed !== undefined) {
          return Object.freeze({kind: 'found' as const, value: observed.value});
        }
        throw new TypeError('InvalidClientNodeValuesStoredPublication');
      });
    };
    const stored = authorityInScope === undefined
      ? journal.withPublisherInstallation(moon, useInstallation)
      : useInstallation(journalInstallation.installation, journalInstallation.policy);
    return {
      stored,
      withCurrent<Result extends SynchronousRuntimeData>(use: () => Result): Result {
        let value!: Result;
        const retained = runtime.clientWithNodeStoredPublicationCurrent(selected, visit => {
          readPublication(rows => {
            visit(rows.recordLoan(), () => { value = use(); });
            return undefined;
          });
        });
        if (runtimeIsError(retained)) throw runtimeField(retained, 0);
        return value;
      },
    };
  }
  function bindPublisher<Original>(operation: PublisherContext, admitted: Original,
      admit: PublisherAdmission<Original>) {
    if (typeof admit !== 'function') throw new TypeError('ClientNodeValuesPublisherUnavailable');
    const {request, attempt, principal, connection, control, current, authorize} = operation;
    const physical = database.observePhysical();
    const requireCurrent = () => journal.withPublisherInstallation(moon, () =>
      current() === true && observeAuthority() === authority && database.observePhysical() === physical);
    const port = control.withNodeValuesPublisherOriginals(request, attempt, undefined, (request, attempt) => {
      const value = checked(admit.call(runtime, admitted, original, request, attempt, principal, connection, publisherAccount, requireCurrent,
        (stage, namespaceId, authorityScopeCid, runDefinitionCid, requestCid, indexCid) => authorize(
          Object.freeze({stage, namespaceId, authorityScopeCid, runDefinitionCid, requestCid, indexCid})) === true));
      if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
        throw new TypeError('ClientNodeValuesPublisherUnavailable');
      }
      return value as object & Readonly<{then?: never}>;
    });
    return {port, assertCurrent(): undefined {
      if (!requireCurrent()) throw new TypeError('Publication Store original changed');
      return undefined;
    }};
  }

  function sealResultPayload({request, attempt, control}: PublisherContext, port: object,
      assertCurrent: () => undefined, commitEntered: () => boolean) {
    const enteredOutputs = new WeakSet<object>();
    return async function sealResult({source, output, definition, invocation, retention, limits, maxBytes,
      bindStorage, signal}: ResultPayload) {
      signal?.throwIfAborted();
      assertCurrent();
      if (commitEntered() || enteredOutputs.has(output)) {
        throw new TypeError('ClientNodeValuesResultPayloadUnavailable');
      }
      const material = runtime.clientNodeResultPayloadGeneration();
      let initial: Parameters<BindPayloadStorage>[1] | undefined;
      const selected = control.withNodeValuesPublisherOriginals(request, attempt, undefined,
        (originalRequest, originalAttempt) => control.withNodeResultPayloadOriginals(definition,
          invocation, retention, (originalDefinition, originalInvocation, originalRetention) => {
            const args: PayloadRequestArguments = [output, port, originalRequest, originalAttempt,
              originalDefinition, originalInvocation, originalRetention, authority, material, maxBytes,
              (key, body, bytes, bodyLimit, fileName, digest, namespace) => {
                if (initial !== undefined || key !== material || namespace !== 'publication_payload') return false;
                initial = {material, body, bytes, bodyLimit, fileName, digest, namespace};
                return true;
              }];
            const value = 'host' in source
              ? checked(runtime.clientPrepareNodeValuesResultPayload(source.host, ...args))
              : 'infer' in source
              ? checked(runtime.clientPrepareNodeInferResultPayload(source.infer, ...args))
              : control.withNodeContentGenerationOriginal(source.generation, generation => {
                return checked(runtime.clientPrepareNodeSerializedResultPayload(
                  source.selection, generation, ...args)) as object & Readonly<{then?: never}>;
              });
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
      if (payload.saveIntent() !== undefined) throw new TypeError('InvalidClientNodeValuesResultPayload');
      const sealed = await payload.writeResult(limits, signal);
      signal?.throwIfAborted();
      assertCurrent();
      return sealed;
    };
  }

  function stageResultPayload({request, attempt, control}: PublisherContext, port: object,
    assertCurrent: () => undefined, commitEntered: () => boolean): OpenResultStage {
    return async ({source, output, definition, invocation, retention, limits, maxBytes, bindStorage, signal}, advance) => {
      signal?.throwIfAborted();
      assertCurrent();
      const opened = await bindStorage.openStaging((store, device, inode, requireCurrent) =>
        control.withNodeValuesPublisherOriginals(request, attempt, undefined,
          (originalRequest, originalAttempt) => control.withNodeResultPayloadOriginals(definition, invocation,
            retention, (originalDefinition, originalInvocation) => {
              const originals = {publisher: port, request: originalRequest, attempt: originalAttempt,
                definition: originalDefinition, invocation: originalInvocation, ledger_device: device,
                ledger_inode: inode, max_bytes: maxBytes, can_begin: () => !commitEntered(), current() {
                  signal?.throwIfAborted();
                  assertCurrent();
                  return requireCurrent();
                }};
              if ('host' in source) {
                const selected = runtime.clientBeginNodeValuesResultStaging(store, source.host, output, originals);
                return checked(selected) as object & Readonly<{then?: never}>;
              }
              if ('infer' in source) {
                const selected = runtime.clientBeginNodeInferResultStaging(store, source.infer, output, originals);
                return checked(selected) as object & Readonly<{then?: never}>;
              }
              return control.withNodeContentGenerationOriginal(source.generation, generation => {
                const selected = runtime.clientBeginNodeSerialResultStaging(store, source.selection, generation, output, originals);
                return checked(selected) as object & Readonly<{then?: never}>;
              });
            })), advance);
      return Object.freeze({
        withdraw: opened.withdraw,
        seal: () => opened.seal(stage => control.withNodeResultPayloadOriginals(definition, invocation, retention,
          (originalDefinition, originalInvocation, originalRetention) => {
            let initial: Parameters<BindPayloadStorage>[1] | undefined;
            signal?.throwIfAborted();
            assertCurrent();
            const selected = checked(runtime.clientPromoteNodeStagedResult(stage,
              originalDefinition, originalInvocation, originalRetention, limits.maxDepth,
              (material, body, bytes, bodyLimit, fileName, digest, namespace) => {
                if (initial !== undefined || namespace !== 'publication_payload') return false;
                initial = {material, body, bytes, bodyLimit, fileName, digest, namespace};
                return true;
              }));
            if (initial === undefined || typeof selected !== 'object' || selected === null) {
              throw new TypeError('InvalidClientNodeValuesResultPayload');
            }
            return {original: selected, initial};
          }), limits, signal),
      });
    };
  }

  function completedResultInventory<Original extends object>(execution: Execution<Original>, plan: CapturedPlan) {
    const inventory = execution.publicationInventory?.occurrences;
    if (execution.status !== 'host-tasks-completed' || inventory === undefined ||
        inventory.length !== plan.results.length || inventory.length !== execution.resultInventory.length) {
      throw new TypeError('InvalidClientNodeValuesCompletedPublication');
    }
    return inventory;
  }

  async function retainCompletedResult<Original extends object>(
    plan: CapturedPlan, index: number, control: FullPublicationControl,
    path: Readonly<{seal: ReturnType<typeof sealResultPayload>}> | Readonly<{stage: OpenResultStage}>,
    {execution, resultSource, bindStorage, resource, signal}: CompletedPayloadOptions<Original>,
  ) {
    const limits = plan.contractLimits;
    const result = plan.results[index];
    function request(original: Original, output: object) {
      return {source: resultSource(original), output, definition: plan.runDefinition, invocation: plan.invocation,
        retention: result.retention, limits, maxBytes: plan.outputLimits.maxWireBytes, bindStorage, signal};
    }
    function retainedPayload(retained: SealedNodeValuesPayload) {
      return {retained, binding: control.inspectNodeValuesSealedBinding(retained.binding, limits)};
    }
    const selected = await execution.retainPublicationResult(index, {...result,
      runDefinition: plan.runDefinition, invocation: plan.invocation, outputLimits: plan.outputLimits,
      contractLimits: limits}, async (original, output) => {
        if (!('seal' in path)) throw new TypeError('ClientNodeValuesResultStagingUnavailable');
        return retainedPayload(await path.seal(request(original, output)));
      }, signal, resource, 'stage' in path ? async (original, output, advance) => {
        const staged = await path.stage(request(original, output), advance);
        return {retain: async () => retainedPayload(await staged.seal()), withdraw: staged.withdraw};
      } : undefined);
    return {retained: selected.retained, orderedRows: selected.orderedRows,
      schema: selected.orderedRows.resultSchemaWire,
      publication: Object.freeze({snapshot: selected.publication.snapshot,
        artifact: capturedContract(selected.publication.artifact),
        derivation: capturedContract(selected.publication.derivation),
        ordering: capturedContract(selected.publication.ordering),
        durableBinding: capturedContract(selected.publication.durableBinding)})};
  }

  function commitEffect(commit: Runtime['clientCommitNodeResumedEffectPublication']) {
    return (draft: object, opened: object, receipts: object, schemas: readonly string[],
        bindPayload: BindResumedEffectPayload, clock: () => bigint, limits: WireLimits, access: ResumedEffectPublicationAccess) => {
      const policy = journalInstallation.policy?.original;
      if (policy === undefined) throw new TypeError('ClientNodeValuesPublisherUnavailable');
      const result = commit.call(runtime, draft, opened, receipts, original,
        schemas, journal.scopedFacts, bindPayload, clock,
        {wire_bytes: limits.maxWireBytes, nodes: limits.maxNodes, depth: limits.maxDepth},
        database.store, {...access, policy, account: publisherAccount});
      if (runtimeIsError(result)) throw runtime.clientNodePublicationWriteError(runtimeField(result, 0));
      return checked(result);
    };
  }

  const installation = Object.freeze({
    accepted(first: AcceptedNodeValuesFirstWrite): object {
      return runtime.clientNodeValuesPublicationOriginal(first);
    },
    async publishCompleted<Original extends object>(operation: Omit<PublisherOperation, 'request' | 'attempt' | 'control'> &
      CompletedPayloadOptions<Original> & Readonly<{
        control: FullPublicationControl; now(): string;
        retainPublisher(publisher: Readonly<{confirmCommittedOriginal(ref: RunReference): string | undefined}>): void;
      }>) {
      const {execution, control, signal, resource, now} = operation;
      const preflight = execution.publicationPreflight as OriginalPreflight | undefined;
      const plan = preflight?.plan as CapturedPlan | undefined;
      if (plan === undefined || preflight === undefined) {
        throw new TypeError('InvalidClientNodeValuesCompletedPublication');
      }
      const inventory = completedResultInventory(execution, plan);
      if (inventory.length === 0 || inventory.length !== preflight.definitions.length ||
          inventory.some((occurrence, index) => occurrence.definitionContract !== preflight.definitions[index])) {
        throw new TypeError('InvalidClientNodeValuesCompletedPublication');
      }
      signal?.throwIfAborted();
      const limits = plan.contractLimits;
      const definitions = preflight.definitions.map(capturedContract);
      const {request, attempt} = preflight;
      const publisher = installation.publisher({...operation, request, attempt});
      operation.retainPublisher(publisher);
      const exported = [];
      for (const index of plan.results.keys()) {
        exported.push(await retainCompletedResult(plan, index, control, {stage: publisher.stageResult}, operation));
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
    captureEffectResult({captureOriginal, ...operation}: PublisherContext & Readonly<{
      captureOriginal: object; control: FullPublicationControl;
    }>) {
      const {port, assertCurrent} = bindPublisher(operation, captureOriginal, runtime.clientInstallNodeEffectCapturePublisher);
      const result = sealResultPayload(operation, port, assertCurrent, () => false);
      return Object.freeze(Object.assign(result, {
        resultAt<Original extends object>(plan: CapturedPlan, index: number, input: CompletedPayloadOptions<Original>) {
          return retainCompletedResult(plan, index, operation.control, {seal: result}, input);
        },
        async dependency({artifact, inputs, localResult, stream, receipt, limits,
          maxBytes, bindStorage, signal}: EffectDependencyPayload) {
          signal?.throwIfAborted();
          assertCurrent();
          const {control, request, attempt} = operation;
          let initial: Parameters<BindPayloadStorage>[1] | undefined;
          const original = control.withNodeValuesPublisherOriginals(request, attempt, undefined,
            (request, attempt) => control.withNodeEffectLocalArtifact(artifact, artifact =>
              checked(runtime.clientPrepareNodeEffectDependencyPayload(captureOriginal, port, request, attempt, authority,
                inputs, localResult, artifact, stream, receipt, limits, maxBytes,
                (material, body, bytes, bodyLimit, fileName, digest, namespace) => {
                  if (namespace !== 'publication_payload') return false;
                  initial = {material, body, bytes, bodyLimit, fileName, digest, namespace};
                  return true;
                })) as object & Readonly<{then?: never}>));
          if (initial === undefined) throw new TypeError('InvalidClientNodeEffectDependencyPayload');
          const payload = bindStorage(original, initial);
          const reuse = payload.saveIntent('effectDependency');
          const sealed = reuse === undefined ? await payload.writeEffectSource() : await reuse();
          signal?.throwIfAborted();
          assertCurrent();
          return sealed;
        },
        async source({source, artifact, inputs, memberIndex, stream, receipt, limits,
          maxBytes, maxRecordBytes, bindStorage, signal}: EffectSourcePayload) {
          signal?.throwIfAborted();
          assertCurrent();
          const {control, request, attempt} = operation;
          let initial: Parameters<BindPayloadStorage>[1] | undefined;
          const original = control.withNodeValuesPublisherOriginals(request, attempt, undefined,
            (request, attempt) => control.withNodeEffectSourcePayloadOriginals(source, artifact, (source, artifact) =>
              checked(runtime.clientPrepareNodeEffectSourcePayload(captureOriginal, port, request, attempt, authority,
                inputs, memberIndex, artifact, source, stream, receipt, limits, maxBytes, maxRecordBytes,
                (material, body, bytes, bodyLimit, fileName, digest, namespace, custodyNamespace, custody) => {
                  if (namespace !== 'publication_payload' || custodyNamespace !== 'effect_source_custody') return false;
                  initial = {material, body, bytes, bodyLimit, fileName, digest, namespace,
                    sourceCustody: {namespace: custodyNamespace, body: custody}};
                  return true;
                })) as object & Readonly<{then?: never}>));
          if (initial === undefined) throw new TypeError('InvalidClientNodeEffectSourcePayload');
          const payload = bindStorage(original, initial);
          const reuse = payload.saveIntent();
          const sealed = reuse === undefined ? await payload.writeEffectSource() : await reuse();
          signal?.throwIfAborted();
          assertCurrent();
          return sealed;
        },
      }));
    },
    commitResumedEffect: commitEffect(runtime.clientCommitNodeResumedEffectPublication),
    commitRecordedEffect: commitEffect(runtime.clientCommitNodeRecordedEffectPublication),
    commitDirectEffect(draft: object, prepared: object, receipts: object, schemas: readonly string[],
        bindPayload: BindResumedEffectPayload, limits: WireLimits, access: ResumedEffectPublicationAccess) {
      const policy = journalInstallation.policy?.original;
      if (policy === undefined) throw new TypeError('ClientNodeValuesPublisherUnavailable');
      const result = runtime.clientCommitNodeDirectEffectPublication(draft, prepared, receipts, original,
        schemas, bindPayload, {wire_bytes: limits.maxWireBytes, nodes: limits.maxNodes, depth: limits.maxDepth},
        database.store, {...access, policy, account: publisherAccount});
      if (runtimeIsError(result)) throw runtime.clientNodePublicationWriteError(runtimeField(result, 0));
      return checked(result);
    },
    publisher(operation: PublisherOperation) {
      if (typeof runtime.clientCheckNodeValuesPublication !== 'function') {
        throw new TypeError('ClientNodeValuesPublisherUnavailable');
      }
      const {accepted, request, attempt, control} = operation;
      const {port, assertCurrent} = bindPublisher(operation, accepted, runtime.clientInstallNodeValuesPublisher);
      function check(stage: Stage, index?: object): undefined {
        return control.withNodeValuesPublisherOriginals(request, attempt, index, (request, attempt, index) => {
          if (checked(runtime.clientCheckNodeValuesPublication(port, request, attempt, authority, stage, index)) !== undefined) {
            throw new TypeError('InvalidClientNodeValuesPublisherReply');
          }
          return undefined;
        });
      }
      let commitIndex: object | undefined;
      const same = bindNodeValuesPublicationCommit(moon, database, accepted, original, assertCurrent,
        stage => check(stage, commitIndex), operation.publicationAccount);
      return Object.freeze({
        check,
        stageResult: stageResultPayload(operation, port, assertCurrent, same.started),
        confirmCommittedOriginal: same.confirmCommittedOriginal,
        commit(evidence: NodeValuesPublicationEvidence, index: object,
          sealed: readonly SealedNodeValuesPayload[], schemas: readonly string[], limits: WireLimits) {
          same.begin();
          commitIndex = index;
          const originals = sealed.slice();
          const schemaWires = schemas.slice();
          return control.withNodeValuesCommitValidation(accepted, evidence, request, attempt, index, assertCurrent,
            validation => same.commit(validation, schemaWires, originals, limits)).catch(same.fail);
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
      });
    },
    withStoredPublicationObservation<Value extends SynchronousRuntimeData>(ref: RunReference,
      authorizedCurrent: () => boolean, fund: SavedFunding,
      consume: (owner: object, view: object, index: object, read: PublicationRead,
        current: () => boolean, saved: object, store: object) => Value,
      authorityInScope?: () => string) {
      return Object.freeze(observeStoredPublication(ref, authorizedCurrent, fund, consume, authorityInScope));
    },
    describeResultWire(ref: RunReference, cancelled: () => boolean, fund: SavedFunding,
      operation: WireLimits & Readonly<{
        resultName: string; principalId: string; purpose: string; attemptId: string; format: string;
      }>, limits: WireLimits, maximumBytes: number, now: () => string, cancelCause: () => unknown): string {
      const value = runtime.clientReadNodeValuesSdkResultDescription(original, scopedJournal,
        namespace, authority, savedAuthorityInScope, ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
        operation.resultName, operation.principalId, operation.purpose, operation.attemptId, operation.format,
        () => journalInstallation.policy?.original, observeAccount,
        fund.body, fund.submission, fund.run, fund.construction, fund.nested, cancelled, cancelCause, now,
        BigInt(maximumBytes), limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
        operation.maxWireBytes, operation.maxNodes, operation.maxDepth);
      if (runtimeIsError(value)) throw runtimeField(value, 0);
      return checked(value) as string;
    },
    readDeliveryAttemptWire(ref: RunReference, cancelled: () => boolean, fund: SavedFunding,
      operation: SavedAttempt, now: () => string): string {
      if (ref.namespaceId !== namespace || savedAuthorityInScope() !== authority) {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      const policy = journalInstallation.policy?.original;
      if (policy === undefined) throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      const {resultName, principal, purpose, attemptId} = operation;
      const value = runtime.clientReadNodeValuesSdkDeliveryAttempt(original, scopedJournal,
        ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, resultName, principal, purpose, attemptId,
        policy, observeAccount, fund.body, fund.submission, fund.run,
        fund.construction, fund.nested, cancelled, now);
      if (runtimeIsError(value)) throw runtimeField(value, 0);
      return checked(value) as string;
    },
    async deliverSavedResult(ref: RunReference, fund: SavedFunding,
      operation: SavedAttempt &
      Readonly<{format: string; maxBytes: number; maxRowBytes: number; maxChunkBytes: number}>,
    io: NodeSavedResultIO, now: () => string): Promise<DeliveryReceipt> {
      if (ref.namespaceId !== namespace || savedAuthorityInScope() !== authority) {
        throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      }
      if (deliveryReadPolicy === undefined) throw new TypeError('ClientNodeValuesDeliveryOriginalUnavailable');
      const {resultName, principal, purpose, attemptId, format, maxRowBytes, maxChunkBytes, maxBytes} = operation;
      const reply = await runtime.clientDriveNodeSavedResult(original, scopedJournal,
        ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, resultName, principal, purpose, attemptId,
        format, deliveryReadPolicy, observeAccount, maxRowBytes, maxChunkBytes,
        BigInt(maxBytes), BigInt(localSqliteFormat.ordinaryReservationLimit), fund.body, fund.submission,
        fund.run, fund.construction, fund.nested, io, now);
      if ('cause' in reply) throw reply.cause;
      return reply.receipt;
    },
    observeRequestCancellationTerminal(run: object, rows: Parameters<Parameters<Database['store']['read']>[0]>[0],
      journalCurrent: () => boolean, fund: SavedFunding): boolean {
      if (typeof runtime.clientObserveNodeValuesRequestCancellationPublication !== 'function') {
        throw new TypeError('ClientNodeValuesRequestCancellationPublicationUnavailable');
      }
      const physical = database.observePhysical();
      return journal.withPublisherInstallation(moon, installation => {
        const current = () => journalCurrent() === true && rows.matchExact([]) &&
          database.observePhysical() === physical && observeAuthority() === authority;
        const observed = checked(runtime.clientObserveNodeValuesRequestCancellationPublication(
          run, installation, original, namespace, observeAuthority(), physicalWords(database),
          runtime.clientBindNodePublicationRead(rows.recordLoan(), fund.body, undefined), current));
        if (typeof observed !== 'boolean' || !current()) {
          throw new TypeError('InvalidClientNodeValuesRequestCancellationPublication');
        }
        return observed;
      });
    },
    matchesRun(request: object, retainedRequestCid: string, retainedBinding: string) {
      return journal.withPublisherInstallation(moon, installation =>
        runtime.clientNodeLocalPublicationStoreMatchesRun(original, installation, request, retainedRequestCid,
          retainedBinding, observeAuthority(), physicalWords(database)) === true);
    },
  });
  return installation;
}
