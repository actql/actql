import {finishResultDeliverySink, ResultDeliveryError, SinkWriteFailure, writeResultDeliverySink,
  type ResultDeliverySink} from './result-delivery.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';
import type {PublicationContract} from '../store-local/publication-contract-store.mjs';
import type {openLocalPublicationStore} from '../store-local/publication-store.mjs';

type Awaitable<T> = T | PromiseLike<T>;
type Limits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Format = 'json' | 'jsonl' | 'csv';
type Exposure = 'exact' | 'unknown_additional';
type LocalStore = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type Store = Pick<LocalStore,
  'confirmCommittedIndex' | 'readPublicationContract' |
  'latestDeliveryRecord' | 'latestDeliveryRecordContract' | 'confirmDeliveryRecord' |
  'appendDeliveryRecord' | 'putPublicationContract' | 'withCommittedResultRows'> &
  Partial<Pick<LocalStore, 'appendDeliveryCompletion' | 'beginDeliveryAttempt'>> & Readonly<{
  createDeliveryAttempt(wire: string, grantWire: string, original?: unknown): Awaitable<AttemptSelection>;
}>;
type ReadDemand = NonNullable<Parameters<Store['confirmCommittedIndex']>[1]>;
type FrameLimits = Parameters<Store['withCommittedResultRows']>[3];
type FrameControl = Parameters<Store['withCommittedResultRows']>[5];
type ResultMetadata = Parameters<Parameters<Store['withCommittedResultRows']>[4]>[0];
type AttemptRequest = Readonly<{resultName: string; format: Format; attemptId: string}>;
type AttemptSelection = Readonly<{created: boolean; original?: unknown; attempt?: unknown}>;
type AttemptOriginal = Readonly<{kind: 'issued'}> | Readonly<{
  kind: 'stored'; contract: PublicationContract; requestedAt: string;
}>;
type AttemptClaim = Readonly<{kind: 'new'; original: AttemptOriginal; streaming: PublicationContract | undefined}> |
  Readonly<{kind: 'retained'; original: AttemptOriginal}>;
type RecordData = Readonly<{
  state: 'streaming' | 'succeeded' | 'failed' | 'cancelled';
  confirmedByteCount: number;
  exposure: Exposure;
  possibleUnconfirmedMaxBytes: number | undefined;
  deliveredSha256: string | undefined;
  receipt: PublicationContract | undefined;
  failureCid: string | undefined;
  observedAt: string;
  cleanupOwnerCids: readonly string[];
}>;
type Control = FrameControl & Readonly<{
  admit(name: 'delivery_attempt', wire: string, limits: Limits): PublicationContract;
  issueDeliveryAttempt(index: PublicationContract, manifest: PublicationContract, grant: PublicationContract,
    request: AttemptRequest & Readonly<{requestedAt: string}>, limits: Limits): PublicationContract;
  captureIssuedDeliveryAttempt?(attempt: PublicationContract, index: PublicationContract,
    manifest: PublicationContract, grant: PublicationContract, limits: Limits): unknown;
  deliveryResultDefinitionCid(manifest: PublicationContract, attempt: PublicationContract): string;
  resultReadGrantAllowsBytes(grant: PublicationContract, bytes: number): boolean;
  resultReadGrantValidAt(grant: PublicationContract, observedAt: string): boolean;
  issueDeliveryRecord(attempt: PublicationContract, previous: PublicationContract | undefined,
    record: RecordData, limits: Limits): PublicationContract;
  prepareResultDeliverySuccess(index: PublicationContract, manifest: PublicationContract,
    grant: PublicationContract, attempt: PublicationContract, streaming: PublicationContract,
    summary: Readonly<{byteCount: number; sha256: string}>, observedAt: string, limits: Limits):
    Readonly<{receipt: PublicationContract; record: PublicationContract}>;
  prepareResultDeliverySerializer(format: Format, schema: string, fields: readonly string[], limits: Limits): unknown;
  beginResultDelivery(serializer: unknown): Uint8Array | string;
  nextResultDeliveryRow(serializer: unknown, row: string): Uint8Array | string;
  finishResultDelivery(serializer: unknown): Uint8Array | string;
  deliveryRecordOriginal(record: PublicationContract): unknown;
}>;
type SelectedPublication = Readonly<{
  store: Store; control: Control; index: PublicationContract; manifest: PublicationContract;
}>;
type Digest = Readonly<{
  update(bytes: Uint8Array): unknown;
  finish(): Awaitable<string>;
}>;
type AuthorityStage =
  Readonly<{stage: 'attempt'}> |
  Readonly<{stage: 'read'; attempt: PublicationContract}> & Omit<ResultMetadata, 'resultFields' | 'resultSchemaWire'> |
  Readonly<{stage: 'write'; attempt: PublicationContract; confirmedByteCount: number; nextByteCount: number}> |
  Readonly<{stage: 'finish'; attempt: PublicationContract; confirmedByteCount: number}> |
  Readonly<{stage: 'receipt'; attempt: PublicationContract; confirmedByteCount?: number}>;
type AuthorityFacts = AttemptRequest & Readonly<{
  index: PublicationContract; manifest: PublicationContract; grant: PublicationContract; observedAt: string;
}> & AuthorityStage;
type Authorize = (facts: AuthorityFacts & Readonly<{sinkCallbackCount: number}>) => Awaitable<boolean>;
type DeliveryOptions = AttemptRequest & Readonly<{
  store: Store;
  control: Control;
  indexKey: WireRunRef;
  grant: PublicationContract;
  limits: Limits;
  frameLimits: FrameLimits;
  now: () => unknown;
  sink: ResultDeliverySink;
  createDigest: () => Digest;
  authorize: Authorize;
  signal: AbortSignal | undefined;
}>;
type AdmittedRow = Readonly<{units: number; window: number}>;
type Workspace = Readonly<{
  metadata: ReadDemand;
  prepare(metadata: ResultMetadata): number;
  row(units: number): AdmittedRow;
  row(wire: string): Awaitable<AdmittedRow>;
  serializer(value: unknown): unknown;
}>;
type RowReply<Value> = Readonly<{failed: false; value: Value} | {failed: true; value: unknown}>;
type ResultDeliveryRowsDriver = (port: Readonly<{
  window(): number;
  grow(units: number): readonly [number, number];
  fund(row: string): Promise<readonly [number, number]>;
  encode(part: 0 | 1 | 2, row: string): Uint8Array;
  read(accept: (row: string) => Promise<RowReply<void>>,
    grow: (needed: number) => Promise<RowReply<number>>, funded: boolean): Promise<unknown>;
  write(bytes: Uint8Array): Promise<void>;
  current(): void;
  failure(code: string): Error;
}>, funded: boolean, limit: number) => Promise<RowReply<void>>;

type DeliveryStorePort = Readonly<{
  issueAttempt(at: string): PublicationContract;
  claim(attempt: PublicationContract, initial: () => RowReply<PublicationContract>): Promise<AttemptClaim>;
  latest(attempt: PublicationContract): Promise<Readonly<{record: PublicationContract; original: unknown}> | undefined>;
  confirm(record: PublicationContract): Promise<void>;
  readReceipt(cid: string): Promise<PublicationContract>;
  issueStreaming(attempt: PublicationContract, at: string): PublicationContract;
  issueFailure(attempt: PublicationContract, streaming: PublicationContract, state: 'failed' | 'cancelled',
    confirmed: number, at: string): PublicationContract;
  issueSuccess(attempt: PublicationContract, streaming: PublicationContract, sha256: string,
    at: string, confirmed: number): Readonly<{receipt: PublicationContract; record: PublicationContract}>;
  putReceipt(receipt: PublicationContract): Promise<void>;
  append(record: PublicationContract): Promise<void>;
  appendCompletion?: ((attempt: PublicationContract, receipt: PublicationContract, record: PublicationContract) =>
    Promise<void>) | undefined;
  child(cause: unknown, use: (stopped: () => Promise<boolean>, retry: () => Promise<void>) => void): void;
  retainFailure(code: PendingDeliveryCode, cause: unknown, cleanup: DeliveryCleanup): Error;
}>;

type ResultDeliveryDriver = (port: Readonly<{
  resolve(): Promise<boolean>;
  clock(): string;
  authorizeAttempt(at: string): Promise<boolean>;
  authorizeWrite(at: string, attempt: PublicationContract, confirmed: number, next: number): Promise<boolean>;
  authorizeFinish(at: string, attempt: PublicationContract, confirmed: number): Promise<boolean>;
  authorizeReceipt(at: string, attempt: PublicationContract, confirmed?: number): Promise<boolean>;
  transfer(attempt: PublicationContract, rows: ResultDeliveryRowsDriver,
    offer: (bytes: Uint8Array) => Promise<RowReply<void>>): Promise<void>;
  write(bytes: Uint8Array): Promise<void>;
  finish(): Promise<void>;
  grantValidAt(at: string): boolean;
  grantAllowsBytes(bytes: number): boolean;
  hash(bytes: Uint8Array): void;
  digest(): Promise<string>;
  cancellationObserved(): boolean;
  store: DeliveryStorePort;
  failure(code: string, cause?: unknown): Error;
}>) => Promise<RowReply<DeliveryReply>>;

type DeliveryReply = Readonly<{attempt: PublicationContract; record: PublicationContract;
  receipt: PublicationContract; idempotent: boolean; byteCount: number; sha256: string}>;

type ChildCleanup = Readonly<{status?: unknown; retry?: unknown}>;
type CleanupCause = Readonly<{cleanupHandle?: ChildCleanup}> | null | undefined;
type CleanupStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type PendingDeliveryCode = 'ResultDeliveryDurabilityPending' | 'ResultDeliveryFailed';
type DeliveryCleanup = Readonly<{
  status(): CleanupStatus;
  retry(): Promise<RowReply<CleanupStatus>>;
}>;

const fail: (code: string, cause?: unknown) => never = (code, cause) => { throw new ResultDeliveryError(code, cause); };
const cidPattern = /^sha256:[0-9a-f]{64}$/u;
const exactKeys = (value: unknown, keys: readonly string[]) => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');
const contractShape = (value: PublicationContract) => exactKeys(value,
  ['name', 'identityField', 'identity', 'wire']) &&
  typeof value.name === 'string' && value.name.length !== 0 &&
  typeof value.identityField === 'string' &&
  cidPattern.test(value.identity) && typeof value.wire === 'string';

function validateStore(store: Store) {
  if (store === null || typeof store !== 'object' ||
      !['confirmCommittedIndex', 'readPublicationContract',
        'createDeliveryAttempt', 'latestDeliveryRecord',
        'latestDeliveryRecordContract', 'confirmDeliveryRecord',
        'appendDeliveryRecord',
        'putPublicationContract', 'withCommittedResultRows']
        .every(name => typeof store[name as keyof Store] === 'function')) {
    fail('InvalidResultDeliveryStore');
  }
}

function validateControl(control: Control) {
  if (control === null || typeof control !== 'object' ||
      !['admit', 'issueDeliveryAttempt', 'deliveryResultDefinitionCid',
        'resultReadGrantAllowsBytes', 'resultReadGrantValidAt',
        'issueDeliveryRecord', 'prepareResultDeliverySuccess',
        'prepareResultDeliverySerializer', 'beginResultDelivery',
        'nextResultDeliveryRow', 'finishResultDelivery', 'deliveryRecordOriginal']
        .every(name => typeof control[name as keyof Control] === 'function')) {
    fail('InvalidResultDeliveryControl');
  }
}

function captureDeliveryClaim(control: Control, admitted: AttemptSelection,
  issued: unknown, limits: Limits, streaming: PublicationContract | undefined): AttemptClaim {
  try {
    if (typeof admitted?.created !== 'boolean') fail('InvalidResultDeliveryAttemptState');
    let original: AttemptOriginal;
    if (admitted.original !== undefined) {
      if (admitted.original !== issued) fail('InvalidResultDeliveryAttemptState');
      original = {kind: 'issued'};
    } else {
      if (admitted.attempt === null ||
          typeof admitted.attempt !== 'object' || Array.isArray(admitted.attempt)) {
        fail('InvalidResultDeliveryAttemptState');
      }
      const contract = control.admit('delivery_attempt', JSON.stringify(admitted.attempt), limits);
      original = {kind: 'stored', contract,
        requestedAt: (JSON.parse(contract.wire) as Readonly<{requested_at: string}>).requested_at};
    }
    return admitted.created ? {kind: 'new', original, streaming} : {kind: 'retained', original};
  } catch (cause) {
    if (cause instanceof ResultDeliveryError) throw cause;
    fail('InvalidResultDeliveryAttemptState', cause);
  }
}

function validateRequest(options: DeliveryOptions) {
  if (!exactKeys(options, [
    'store', 'control', 'indexKey', 'grant', 'resultName', 'format',
    'attemptId', 'limits', 'frameLimits', 'now', 'sink', 'createDigest',
    'authorize', 'signal',
  ]) || !exactKeys(options.indexKey, [
    'namespaceId', 'authorityScopeCid', 'runDefinitionCid',
  ]) || typeof options.indexKey.namespaceId !== 'string' ||
      options.indexKey.namespaceId.length === 0 ||
      !cidPattern.test(options.indexKey.authorityScopeCid) ||
      !cidPattern.test(options.indexKey.runDefinitionCid) ||
      !contractShape(options.grant) ||
      typeof options.resultName !== 'string' ||
      options.resultName.length === 0 ||
      !['json', 'jsonl', 'csv'].includes(options.format) ||
      typeof options.attemptId !== 'string' ||
      options.attemptId.length === 0 ||
      !exactKeys(options.limits, [
        'maxWireBytes', 'maxNodes', 'maxDepth',
      ]) || !Object.values(options.limits).every(value =>
        Number.isSafeInteger(value) && value > 0) ||
      !exactKeys(options.frameLimits, [
        'maxRowBytes', 'maxDepth', 'maxFrameBytes',
      ]) || !Object.values(options.frameLimits).every(value =>
        Number.isSafeInteger(value) && value > 0) ||
      typeof options.now !== 'function' ||
      typeof options.sink?.write !== 'function' ||
      typeof options.sink?.finish !== 'function' ||
      typeof options.createDigest !== 'function' ||
      typeof options.authorize !== 'function' ||
      options.signal !== undefined &&
        (options.signal === null ||
          typeof options.signal.throwIfAborted !== 'function')) {
    fail('InvalidResultDeliveryRequest');
  }
}

async function requireCurrentAuthorization(authorize: Authorize, facts: AuthorityFacts, sinkCallbackCount: number) {
  if (await authorize(Object.freeze({...facts, sinkCallbackCount})) !== true) {
    fail('ResultDeliveryDenied');
  }
}

function trustedNow(now: DeliveryOptions['now']) {
  const value = now();
  if (typeof value !== 'string' || value.length === 0) {
    fail('InvalidResultDeliveryClock');
  }
  return value;
}

class DeliveryRecordDurabilityFailure extends ResultDeliveryError {
  declare cleanupErrors: readonly unknown[];
  declare cleanupPending: boolean;
  declare cleanupHandle: Readonly<{
    status(): CleanupStatus;
    retry(): Promise<CleanupStatus>;
  }>;
}

function deliveryChild(error: unknown, use: Parameters<DeliveryStorePort['child']>[1]) {
  const child = (error as CleanupCause)?.cleanupHandle;
  if (child === undefined) return;
  const {status, retry} = child;
  const stopped = typeof status === 'function' && typeof retry === 'function'
    ? async () => {
      const observation: unknown = await Reflect.apply(status, child, []);
      return Object.getOwnPropertyDescriptor(observation ?? {}, 'pending')?.value === false;
    }
    : async () => fail('ResultDeliveryDurabilityPending');
  use(stopped, async () => { await Reflect.apply(retry as () => unknown, child, []); });
}

function pendingRecordFailure(code: PendingDeliveryCode, reason: unknown, cleanup: DeliveryCleanup) {
  const failure = new DeliveryRecordDurabilityFailure(code, reason);
  let retrying: Promise<CleanupStatus> | undefined;
  const update = (current: CleanupStatus) => {
    failure.cleanupPending = current.pending;
    failure.cleanupErrors = current.errors;
    return current;
  };
  failure.cleanupHandle = Object.freeze({
    status: cleanup.status,
    retry() {
      return retrying ??= Promise.resolve().then(() => physicalRowReply(cleanup.retry()))
        .then(update).finally(() => { retrying = undefined; });
    },
  });
  update(cleanup.status());
  return failure;
}

function unwrapReply<Value>(result: RowReply<Value>): Value {
  if (result.failed) throw result.value;
  return result.value;
}

async function physicalRowReply<Value>(reply: Promise<RowReply<Value>>): Promise<Value> {
  return unwrapReply(await reply);
}

function emptyDeliveryRecord(state: RecordData['state'], observedAt: string): RecordData {
  return {state, confirmedByteCount: 0, exposure: 'exact', observedAt, cleanupOwnerCids: [],
    possibleUnconfirmedMaxBytes: undefined, deliveredSha256: undefined, receipt: undefined, failureCid: undefined};
}

function resultDeliveryRuntime() {
  return import(new URL(
    '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url).href);
}

export async function resultAccessClock() {
  const runtime = await resultDeliveryRuntime();
  return runtime.clientBindResultAccessClock as
    (initial: string, notBefore: (first: string, second: string) => boolean) =>
      (at: string, offeredAt?: string) => boolean;
}

export async function deliverPublishedResult(
  options: DeliveryOptions, resolvedPublication?: SelectedPublication, workspace?: Workspace,
) {
  validateRequest(options);
  validateStore(options.store);
  validateControl(options.control);
  const {store, control, indexKey, grant, resultName, format, attemptId,
    limits, frameLimits, now, sink, createDigest, authorize, signal} = options;
  // Existing delivery-local state identifies actual application output
  // callbacks, not internal awaits or another public authorization frame.
  let sinkCallbackCount = 0;
  const readDemand = workspace?.metadata;
  const demandArgument: [ReadDemand?] = readDemand === undefined ? [] : [readDemand];
  const appendCompletion = store.appendDeliveryCompletion;
  if (appendCompletion !== undefined && typeof appendCompletion !== 'function') {
    fail('InvalidResultDeliveryStore');
  }
  const beginAttempt = store.beginDeliveryAttempt;
  if (beginAttempt !== undefined && typeof beginAttempt !== 'function') {
    fail('InvalidResultDeliveryStore');
  }
  // The access owner has already read these immutable typed contracts. This
  // operation-local handoff is neither a read grant nor a cross-call cache.
  // Capture it before the current-head await and preserve the generic path
  // for callers that have not resolved a publication in this operation.
  if (resolvedPublication !== undefined) {
    if (!exactKeys(resolvedPublication, ['store', 'control', 'index', 'manifest']) ||
        resolvedPublication.store !== store || resolvedPublication.control !== control ||
        !contractShape(resolvedPublication.index) ||
        !contractShape(resolvedPublication.manifest) ||
        resolvedPublication.index.name !== 'public_index_entry' ||
        resolvedPublication.manifest.name !== 'result_manifest' ||
        !Object.isFrozen(resolvedPublication.index) ||
        !Object.isFrozen(resolvedPublication.manifest)) {
      fail('InvalidResultDeliveryRequest');
    }
  }
  const retainedIndex = resolvedPublication?.index;
  const retainedManifest = resolvedPublication?.manifest;
  const indexCid = retainedIndex?.identity;
  const manifestCid = retainedManifest?.identity;

  let index!: PublicationContract, manifest!: PublicationContract;
  let writeFailure: SinkWriteFailure | undefined;
  let digest!: Digest;
  const authorizationFacts = () => ({index, manifest, grant, resultName, format, attemptId});
  const authorizeAt = async (observedAt: string, stage: AuthorityStage) =>
    await authorize(Object.freeze({...authorizationFacts(), observedAt, sinkCallbackCount, ...stage})) === true;
  const drive = (await resultDeliveryRuntime()).clientDriveResultDelivery as ResultDeliveryDriver;
  return physicalRowReply(drive({
    async resolve() {
      signal?.throwIfAborted();
      const entry = await store.confirmCommittedIndex(indexKey, ...demandArgument);
      if (entry === undefined || retainedIndex !== undefined &&
          (entry.public_index_entry_cid !== indexCid || entry.result_manifest_cid !== manifestCid)) return false;
      index = retainedIndex ?? await store.readPublicationContract(
        entry.public_index_entry_cid, 'public_index_entry', ...demandArgument);
      manifest = retainedManifest ?? await store.readPublicationContract(
        entry.result_manifest_cid, 'result_manifest', ...demandArgument);
      return true;
    },
    clock: () => trustedNow(now),
    authorizeAttempt: at => authorizeAt(at, {stage: 'attempt'}),
    authorizeWrite: (at, attempt, confirmedByteCount, nextByteCount) =>
      authorizeAt(at, {stage: 'write', attempt, confirmedByteCount, nextByteCount}),
    authorizeFinish: (at, attempt, confirmedByteCount) =>
      authorizeAt(at, {stage: 'finish', attempt, confirmedByteCount}),
    authorizeReceipt: (at, attempt, confirmedByteCount) =>
      authorizeAt(at, {stage: 'receipt', attempt,
        ...(confirmedByteCount === undefined ? {} : {confirmedByteCount})}),
    async transfer(attempt, sendRows, offer) {
      const resultDefinitionCid = control.deliveryResultDefinitionCid(manifest, attempt);
      digest = createDigest();
      if (digest === null || typeof digest !== 'object' ||
          typeof digest.update !== 'function' || typeof digest.finish !== 'function') {
        fail('InvalidResultDeliveryDigest');
      }
      const encoder = new TextEncoder();
      const asBytes = (value: Uint8Array | string) => {
        if (typeof value === 'string') return encoder.encode(value);
        if (value instanceof Uint8Array) return value;
        return fail('InvalidResultDeliveryChunk');
      };
      await store.withCommittedResultRows(
        indexKey, resultDefinitionCid,
        authorization => authorization.resultDefinitionCid === resultDefinitionCid,
        frameLimits,
        async (metadata, readRows) => {
          await requireCurrentAuthorization(authorize, {
            ...authorizationFacts(), attempt, stage: 'read', observedAt: trustedNow(now),
            durableResultBindingCid: metadata.durableResultBindingCid,
            logicalResultCid: metadata.logicalResultCid,
            resultSchemaCid: metadata.resultSchemaCid,
            rowCount: metadata.rowCount, payloadBytes: metadata.payloadBytes,
          }, sinkCallbackCount);
          const extent = (value: number | undefined) => Number.isSafeInteger(value) ? value! : NaN;
          const admission = (row: AdmittedRow) => [extent(row?.units), extent(row?.window)] as const;
          let serializer: unknown;
          await physicalRowReply(sendRows({
            window: () => extent(workspace!.prepare(metadata)),
            grow: units => admission(workspace!.row(units)),
            fund: async row => admission(await workspace!.row(row)),
            encode(part, row) {
              if (part === 0) {
                serializer = control.prepareResultDeliverySerializer(format,
                  metadata.resultSchemaWire, metadata.resultFields, limits);
                workspace?.serializer(serializer);
                return asBytes(control.beginResultDelivery(serializer));
              }
              return asBytes(part === 1 ? control.nextResultDeliveryRow(serializer, row)
                : control.finishResultDelivery(serializer));
            },
            async read(accept, grow, funded) {
              const row = (text: string) => physicalRowReply(accept(text));
              if (funded) await readRows(row, needed => physicalRowReply(grow(needed)));
              else await readRows(row);
            },
            write: bytes => physicalRowReply(offer(bytes)),
            current: () => signal?.throwIfAborted(),
            failure: code => new ResultDeliveryError(code),
          }, workspace !== undefined, Math.min(frameLimits.maxFrameBytes, limits.maxWireBytes)));
        },
        control, attempt.identity, ...demandArgument,
      );
    },
    async write(bytes) {
      signal?.throwIfAborted();
      sinkCallbackCount++;
      try { await writeResultDeliverySink(sink, bytes, signal); }
      catch (cause) {
        if (cause instanceof SinkWriteFailure) writeFailure = cause;
        throw cause;
      }
    },
    async finish() {
      signal?.throwIfAborted();
      sinkCallbackCount++;
      await finishResultDeliverySink(sink, signal);
    },
    grantValidAt: observedAt => control.resultReadGrantValidAt(grant, observedAt),
    grantAllowsBytes: bytes => control.resultReadGrantAllowsBytes(grant, bytes),
    hash(bytes) { digest.update(bytes); },
    async digest() {
      const delivered = await digest.finish();
      return typeof delivered === 'string' ? delivered : '';
    },
    cancellationObserved: () => signal?.aborted === true,
    store: {
      issueAttempt: requestedAt => control.issueDeliveryAttempt(index, manifest, grant,
        {resultName, format, attemptId, requestedAt}, limits),
      async claim(attempt, initial) {
        const original = typeof control.captureIssuedDeliveryAttempt === 'function'
          ? control.captureIssuedDeliveryAttempt(attempt, index, manifest, grant, limits) : undefined;
        if (beginAttempt === undefined || original === undefined) {
          const admitted = await store.createDeliveryAttempt(attempt.wire, grant.wire, original);
          return captureDeliveryClaim(control, admitted, original, limits, undefined);
        }
        const streaming = unwrapReply(initial());
        const admitted = await Reflect.apply(beginAttempt, store, [original, streaming]);
        return captureDeliveryClaim(control, admitted, original, limits, streaming);
      },
      async latest(attempt) {
        const record = await store.latestDeliveryRecordContract(attempt.identity);
        return record === undefined ? undefined : {record, original: control.deliveryRecordOriginal(record)};
      },
      async confirm(record) { await store.confirmDeliveryRecord(record.wire); },
      readReceipt: cid => store.readPublicationContract(cid, 'result_delivery_receipt'),
      issueStreaming: (attempt, at) => control.issueDeliveryRecord(attempt, undefined,
        emptyDeliveryRecord('streaming', at), limits),
      issueFailure: (attempt, streaming, state, confirmedByteCount, at) =>
        control.issueDeliveryRecord(attempt, streaming, {
          ...emptyDeliveryRecord(state, at),
          confirmedByteCount: confirmedByteCount + (writeFailure?.confirmedBytes ?? 0),
          exposure: writeFailure?.exposure ?? 'exact',
          possibleUnconfirmedMaxBytes: writeFailure?.possibleUnconfirmedMaxBytes,
        }, limits),
      issueSuccess: (attempt, streaming, sha256, at, byteCount) =>
        control.prepareResultDeliverySuccess(index, manifest, grant, attempt, streaming, {byteCount, sha256}, at, limits),
      async putReceipt(receipt) { await store.putPublicationContract(receipt.name, receipt.wire); },
      async append(record) { await store.appendDeliveryRecord(record.wire); },
      appendCompletion: appendCompletion === undefined ? undefined : async (attempt, receipt, record) => {
        await Reflect.apply(appendCompletion, store, [attempt, receipt, record]);
      },
      child: deliveryChild,
      retainFailure: pendingRecordFailure,
    },
    failure: (code, cause) => cause instanceof ResultDeliveryError ? cause : new ResultDeliveryError(code, cause),
  }));
}
