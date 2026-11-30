import {checked, type SynchronousRuntimeData} from './runtime-result.mjs';
import {runtimeIsError, runtimeOptionalField} from './compiler-binding.generated.mjs';
import type {bindLocalSqliteRecordRows} from '../store-local/local-sqlite-record-rows.mjs';
import type {PublicationContract} from '../store-local/publication-contract-store.mjs';

import type {WireResultDescription} from '../../packages/client-wire/index.js';

type LocalNodeReadClockRuntime = Readonly<{
  clientSelectLocalNodeReadClock(authorizedAt: string): unknown;
}>;
declare const localNodeReadClock: unique symbol;
type LocalNodeReadClockOriginal = Readonly<{[localNodeReadClock]: true}>;

export function selectLocalNodeReadClock(moon: unknown, authorizedAt: string) {
  const runtime = moon as LocalNodeReadClockRuntime;
  if (typeof runtime?.clientSelectLocalNodeReadClock !== 'function') {
    throw new TypeError('LocalNodeReadClockUnavailable');
  }
  const selected = runtime.clientSelectLocalNodeReadClock(authorizedAt);
  if (runtimeIsError(selected)) throw new RangeError('InvalidLocalNodeReadClock');
  const value = checked(selected);
  const original = runtimeOptionalField(value, 0);
  const expiresAt = runtimeOptionalField(value, 1);
  if (original === null || typeof original !== 'object' || typeof expiresAt !== 'string') {
    throw new TypeError('InvalidLocalNodeReadClockProjection');
  }
  return Object.freeze({original: original as LocalNodeReadClockOriginal, authorizedAt, expiresAt});
}

type JournalWord64Domain = 'i64' | 'u64';
type JournalWord64 = readonly [low: number, high: number];

export type PublicationCapacity = Readonly<{requiredBytes: number; objectCount: number; maxObjectBytes: number}>;
type Extent = Readonly<{bytes: bigint; objects: bigint}>;
type PublicationCapacityLimit = Extent & Readonly<{maxObjectBytes: number}>;
export type PublicationCapacityFits = (used: Extent, reserved: Extent,
  needed: PublicationCapacity, limit: PublicationCapacityLimit) => boolean;

export function checkNodePublicationCapacity(moon: unknown, ...[used, reserved, needed, limit]:
  Parameters<PublicationCapacityFits>): boolean {
  const runtime = moon as Readonly<{clientPublicationCapacityFits(values: readonly bigint[]): unknown}>;
  if (typeof runtime?.clientPublicationCapacityFits !== 'function') {
    throw new TypeError('PublicationCapacityCommonUnavailable');
  }
  const values = [used.bytes, used.objects, reserved.bytes, reserved.objects,
    BigInt(needed.requiredBytes), BigInt(needed.objectCount), limit.bytes, limit.objects,
    BigInt(needed.maxObjectBytes), BigInt(limit.maxObjectBytes)];
  return values.every(value => BigInt.asIntN(64, value) === value) &&
    runtime.clientPublicationCapacityFits(values) === true;
}

// The Common JS bridge exposes each word as an exact unsigned Number.
// Keep the scalar as BigInt on the Node side, including at SQLite.
export function decodeJournalWord64(low: number, high: number, domain: JournalWord64Domain): bigint {
  if (!Number.isInteger(low) || low < 0 || low > 0xffff_ffff ||
      !Number.isInteger(high) || high < 0 || high > 0xffff_ffff) {
    throw new TypeError('InvalidJournalWord64');
  }
  const bits = (BigInt(high) << 32n) | BigInt(low);
  return domain === 'i64' ? BigInt.asIntN(64, bits) : bits;
}

export function encodeJournalWord64(value: bigint, domain: JournalWord64Domain): JournalWord64 {
  if (typeof value !== 'bigint' ||
      (domain === 'i64' ? BigInt.asIntN(64, value) : BigInt.asUintN(64, value)) !== value) {
    throw new TypeError('InvalidJournalWord64');
  }
  const bits = BigInt.asUintN(64, value);
  return [Number(BigInt.asUintN(32, bits)), Number(bits >> 32n)];
}

type NodeJournalPhysicalIdentity = Readonly<{connection: object; device: bigint; inode: bigint}>;
type NodeJournalPhysicalReadSample = NodeJournalPhysicalIdentity & Readonly<{dataVersionRaw: number}>;
type NodeJournalStampedStore<Rows> = Readonly<{
  physicalIdentity: NodeJournalPhysicalIdentity | undefined;
  readStamped<Result extends SynchronousRuntimeData>(
    body: (rows: Rows, sample: NodeJournalPhysicalReadSample) => Result,
  ): Result;
}>;
declare const nodeJournalReadStamp: unique symbol;
type NodeJournalReadStamp = Readonly<{[nodeJournalReadStamp]: true}>;
type NodeJournalStampRuntime = Readonly<{
  clientBindJournalPhysicalConnection(deviceLow: number, deviceHigh: number, inodeLow: number,
    inodeHigh: number): unknown;
  clientObserveJournalPhysicalReadStamp(original: object, deviceLow: number, deviceHigh: number,
    inodeLow: number, inodeHigh: number, dataVersionRaw: number): unknown;
}>;

function createNodeJournalStampProjection(
  runtime: NodeJournalStampRuntime, store: Pick<NodeJournalStampedStore<unknown>, 'physicalIdentity'>,
) {
  const identity = store.physicalIdentity;
  if (identity === undefined) throw new Error('NodeJournalPhysicalIdentityUnavailable');
  const {connection, device, inode} = identity;
  const commonConnection = checked(runtime.clientBindJournalPhysicalConnection(
    ...encodeJournalWord64(device, 'u64'), ...encodeJournalWord64(inode, 'u64'),
  ));
  if (typeof commonConnection !== 'object' || commonConnection === null) {
    throw new TypeError('InvalidNodeJournalPhysicalConnection');
  }
  const observe = (sample: NodeJournalPhysicalReadSample): NodeJournalReadStamp => {
    const {dataVersionRaw} = sample;
    if (sample.connection !== connection || !Number.isInteger(dataVersionRaw) ||
        dataVersionRaw < -0x8000_0000 || dataVersionRaw > 0x7fff_ffff) {
      throw new TypeError('InvalidNodeJournalReadStampSample');
    }
    const observed = runtime.clientObserveJournalPhysicalReadStamp(
      commonConnection, ...encodeJournalWord64(sample.device, 'u64'),
      ...encodeJournalWord64(sample.inode, 'u64'), dataVersionRaw,
    );
    if (runtimeIsError(observed)) throw new Error('NodeJournalReadStampChanged');
    const stamp = checked(observed);
    if (typeof stamp !== 'object' || stamp === null) throw new TypeError('InvalidNodeJournalReadStamp');
    return stamp as NodeJournalReadStamp;
  };
  return {connection: commonConnection, observe};
}

type NodeJournalWriteStampedStore<ReadRows, WriteRows> = NodeJournalStampedStore<ReadRows> & Readonly<{
  read<Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result): Result;
  writeStamped<Result extends SynchronousRuntimeData>(
    body: (rows: WriteRows, sample: NodeJournalPhysicalReadSample) => Result,
    onRollbackAcknowledged?: () => undefined,
  ): Result;
}>;
declare const nodeJournalFactStamp: unique symbol;
type NodeJournalFactStamp = Readonly<{[nodeJournalFactStamp]: true}>;
const readOriginalAfterUncertainWrite = Symbol('readOriginalAfterUncertainWrite');
export type NodeJournalFactStore<ReadRows, WriteRows> = Readonly<{
  read<Result extends SynchronousRuntimeData>(body: (rows: ReadRows, stamp: NodeJournalFactStamp) => Result): Result;
  [readOriginalAfterUncertainWrite]<Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result): Result;
  recoverConfirmedWrite(primary: unknown, confirm: (rows: ReadRows) => boolean): boolean;
  write<Result extends SynchronousRuntimeData>(
    body: (rows: WriteRows) => Result,
    onRollbackAcknowledged?: () => undefined,
  ): Readonly<{result: Result; stamp: NodeJournalFactStamp}>;
}>;

type NodeJournalFactRuntime = Readonly<{
  clientBindJournalFactGeneration(connection: object): unknown;
  clientReadJournalFactStamp(generation: object, stamp: NodeJournalReadStamp): unknown;
  clientBeginJournalFactWrite(generation: object, stamp: NodeJournalReadStamp): unknown;
  clientAcknowledgeJournalFactWrite(generation: object, write: object): unknown;
  clientAcknowledgeJournalFactRollback(generation: object, write: object): void;
  clientInvalidateJournalFacts(generation: object): void;
}>;

// Bind this once to the selected physical Store. Recovery of a lost reply
// remains the existing author's read-only operation on that original.
export function prepareNodeJournalFactStore(moon: unknown):
  <ReadRows, WriteRows>(store: NodeJournalWriteStampedStore<ReadRows, WriteRows>) => NodeJournalFactStore<ReadRows, WriteRows> {
  const runtime = moon as NodeJournalFactRuntime & NodeJournalStampRuntime;
  if (typeof runtime?.clientBindJournalPhysicalConnection !== 'function' ||
      typeof runtime.clientObserveJournalPhysicalReadStamp !== 'function') {
    throw new TypeError('NodeJournalReadStampUnavailable');
  }
  if (typeof runtime?.clientBindJournalFactGeneration !== 'function' ||
      typeof runtime.clientReadJournalFactStamp !== 'function' ||
      typeof runtime.clientBeginJournalFactWrite !== 'function' ||
      typeof runtime.clientAcknowledgeJournalFactWrite !== 'function' ||
      typeof runtime.clientAcknowledgeJournalFactRollback !== 'function' ||
      typeof runtime.clientInvalidateJournalFacts !== 'function') {
    throw new TypeError('NodeJournalFactStoreUnavailable');
  }
  return <ReadRows, WriteRows>(store: NodeJournalWriteStampedStore<ReadRows, WriteRows>) =>
    bindPreparedNodeJournalFactStore(runtime, store);
}

export function bindNodeJournalFactStore<ReadRows, WriteRows>(
  moon: unknown, store: NodeJournalWriteStampedStore<ReadRows, WriteRows>,
) {
  return prepareNodeJournalFactStore(moon)(store);
}

function bindPreparedNodeJournalFactStore<ReadRows, WriteRows>(
  runtime: NodeJournalFactRuntime & NodeJournalStampRuntime,
  store: NodeJournalWriteStampedStore<ReadRows, WriteRows>,
) {
  const {connection, observe} = createNodeJournalStampProjection(runtime, store);
  const opaque = (result: unknown, failure: string) => {
    if (typeof result !== 'object' || result === null) throw new TypeError(failure);
    return result;
  };
  const bindGeneration = () => opaque(runtime.clientBindJournalFactGeneration(connection), 'InvalidNodeJournalFactGeneration');
  let generation = bindGeneration();
  let uncertainWrite: Readonly<{primary: unknown}> | undefined;
  return Object.freeze({
    read<Result extends SynchronousRuntimeData>(body: (rows: ReadRows, stamp: NodeJournalFactStamp) => Result): Result {
      try {
        return store.readStamped((rows, sample) => {
          const original = checked(runtime.clientReadJournalFactStamp(generation, observe(sample)));
          return body(rows, opaque(original, 'InvalidNodeJournalFactStamp') as NodeJournalFactStamp);
        });
      } catch (primary) {
        runtime.clientInvalidateJournalFacts(generation);
        throw primary;
      }
    },
    [readOriginalAfterUncertainWrite]<Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result): Result {
      return store.read(body);
    },
    // An exact owner-specific recovery can resume fresh observations on the
    // same connection. The retired generation and all its stamps stay dead.
    recoverConfirmedWrite(primary: unknown, confirm: (rows: ReadRows) => boolean): boolean {
      const pending = uncertainWrite;
      if (pending === undefined || !Object.is(pending.primary, primary)) return false;
      const confirmed = store.readStamped((rows, sample) => {
        observe(sample);
        return confirm(rows) === true;
      });
      if (!confirmed || uncertainWrite !== pending) return false;
      generation = bindGeneration();
      uncertainWrite = undefined;
      return true;
    },
    write<Result extends SynchronousRuntimeData>(
      body: (rows: WriteRows) => Result,
      onRollbackAcknowledged?: () => undefined,
    ) {
      let write: object | undefined;
      let rollbackAcknowledged = false;
      try {
        const result = store.writeStamped((rows, sample) => {
          const original = checked(runtime.clientBeginJournalFactWrite(generation, observe(sample)));
          write = opaque(original, 'InvalidNodeJournalFactWrite');
          return body(rows);
        }, () => {
          rollbackAcknowledged = true;
          return undefined;
        });
        // The Store has confirmed its original COMMIT and returned through
        // its still-current scope. The captured pre-write mark is in write.
        if (write === undefined) throw new Error('NodeJournalFactWriteUnavailable');
        const stamp = checked(runtime.clientAcknowledgeJournalFactWrite(generation, write));
        return Object.freeze({result, stamp: opaque(stamp, 'InvalidNodeJournalFactStamp') as NodeJournalFactStamp});
      } catch (primary) {
        try {
          if (write !== undefined && rollbackAcknowledged) {
            runtime.clientAcknowledgeJournalFactRollback(generation, write);
            onRollbackAcknowledged?.();
          } else {
            // An exception can follow COMMIT. Only the physical owner can
            // acknowledge that this same write instead rolled back.
            runtime.clientInvalidateJournalFacts(generation);
            if (write !== undefined) uncertainWrite = {primary};
          }
        } finally {
          throw primary;
        }
      }
    },
  });
}

type JournalRecordTarget = Readonly<{namespace_name: string; key: string}>;
type JournalExactRecord = Readonly<{target: JournalRecordTarget; revision: JournalWord64; body: Uint8Array}>;
type JournalRecordMutation = Readonly<{target: JournalRecordTarget;
  expected_revision: JournalWord64 | undefined; body: Uint8Array}>;
type DeliveryStorageIntent = Readonly<{
  guards: readonly JournalExactRecord[];
  mutations: readonly JournalRecordMutation[];
}>;
type JournalRecordRows = ReturnType<typeof bindLocalSqliteRecordRows>;
type JournalReadRows = Pick<JournalRecordRows, 'observe' | 'copyExact'>;
type FundJournalBody = (bodyBytes: JournalWord64) => boolean;
type JournalObservedHeader = Readonly<{key: string; revision: JournalWord64; body_bytes: JournalWord64}>;
type PhysicalRecordHeader = NonNullable<ReturnType<JournalReadRows['observe']>>;
type StorageGuardVisit = (namespace: string, key: string, low: number, high: number, body: Uint8Array) => boolean;
type StorageMutationVisit = (namespace: string, key: string, compare: boolean, low: number, high: number,
  body: Uint8Array) => boolean;
type StoragePlanVisit = (guard: StorageGuardVisit, mutation: StorageMutationVisit) => boolean;

export function journalNonnegativeI64(words: JournalWord64): bigint {
  const value = decodeJournalWord64(words[0], words[1], 'i64');
  if (value < 0n) throw new TypeError('InvalidJournalWord64');
  return value;
}

// The original Common Read supplies the ceiling and owns the copy charge.
// Both operations use the same borrowed Store rows, physical target and header.
export function bindDeliveryStorageRead(
  rows: JournalReadRows,
  fundBody: FundJournalBody,
  kind: 'key' | 'singleton' = 'key',
) {
  if (kind !== 'key' && kind !== 'singleton') throw new TypeError('InvalidDeliveryStorageReadKind');
  return (namespaceName: string, key: string, maxBodyBytes: JournalWord64) => {
    const maximum = journalNonnegativeI64(maxBodyBytes);
    const target: Parameters<JournalReadRows['observe']>[0] = {kind, key: {namespace: namespaceName, key}};
    const header = rows.observe(target);
    if (header === undefined) return undefined;
    if (header.bodyBytes > maximum) {
      throw new RangeError('DeliveryStorageReadCapacityExceeded');
    }
    return copyDeliveryStorageBody(rows, target, header, fundBody);
  };
}

function copyDeliveryStorageBody(
  rows: JournalReadRows,
  target: Parameters<JournalReadRows['copyExact']>[0],
  header: PhysicalRecordHeader,
  fundBody: FundJournalBody,
) {
  if (fundBody(encodeJournalWord64(header.bodyBytes, 'i64')) !== true) {
    throw new RangeError('DeliveryStorageReadCapacityExceeded');
  }
  return {
    key: header.key,
    revision: encodeJournalWord64(header.revision, 'i64'),
    body: rows.copyExact(target, header),
  };
}

// S1 point operations on this one original Read or Write loan. Common can
// observe presence without a body and chooses whether an exact copy is due.
export function bindDeliveryStoragePoints(
  rows: JournalReadRows & Pick<JournalRecordRows, 'matchExact'>,
  fundBody: FundJournalBody,
) {
  const observations = new WeakMap<JournalObservedHeader,
    Readonly<{namespace: string; key: string; header: PhysicalRecordHeader}>>();
  return Object.freeze({
    observe_header({namespace_name, key}: JournalRecordTarget): JournalObservedHeader | undefined {
      const header = rows.observe({kind: 'key', key: {namespace: namespace_name, key}});
      if (header === undefined) return undefined;
      const observed = Object.freeze({
        key: header.key,
        revision: Object.freeze(encodeJournalWord64(header.revision, 'i64')),
        body_bytes: Object.freeze(encodeJournalWord64(header.bodyBytes, 'i64')),
      });
      observations.set(observed, {namespace: namespace_name, key, header});
      return observed;
    },
    read_exact_body({namespace_name, key}: JournalRecordTarget, observed: JournalObservedHeader) {
      const original = observations.get(observed);
      if (original === undefined || original.namespace !== namespace_name || original.key !== key) {
        throw new TypeError('ForeignDeliveryStorageHeader');
      }
      rows.matchExact([]);
      return copyDeliveryStorageBody(rows, {kind: 'key', key: {namespace: namespace_name, key}},
        original.header, fundBody);
    },
  });
}

type NodeSavedRunReference = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type NodeSavedRunRowRead = (
  namespace: string, key: string,
  material: (key: string, low: number, high: number, body: Uint8Array) => unknown,
  missing: unknown,
) => unknown;
declare const nodeSavedRunInspection: unique symbol;
type NodeSavedRunInspection = Readonly<{[nodeSavedRunInspection]: true}>;
declare const nodeSavedRunSnapshot: unique symbol;
type NodeSavedRunSnapshot = Readonly<{[nodeSavedRunSnapshot]: true}>;
type NodeSavedRunInspector = (row: NodeSavedRunInspection) => unknown;
type NodeSavedRunRuntime = Readonly<{
  clientReadJournalSavedRunOriginal(
    namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
    read: NodeSavedRunRowRead, inspect: NodeSavedRunInspector, current: () => boolean,
  ): unknown;
}>;

// Saved borrows the same Common generation as the selected Store's writer.
// Current belongs to the existing named Result operation after its external
// authority decision. The row loan ends with this synchronous read.
export function bindNodeSavedRunOriginal(
  moon: unknown,
  journal: Pick<DeliveryPlanStore, 'read'>,
  inspect: NodeSavedRunInspector,
  fundBody: FundJournalBody,
) {
  const runtime = moon as NodeSavedRunRuntime;
  if (typeof runtime?.clientReadJournalSavedRunOriginal !== 'function') {
    throw new TypeError('NodeSavedRunOriginalUnavailable');
  }
  return (reference: NodeSavedRunReference, current: () => boolean) => {
    const authorized = () => current() === true;
    if (!authorized()) throw new Error('NodeSavedRunCurrentRefused');
    return journal.read((rows, stamp) => {
      const point = bindDeliveryStoragePoints(rows, fundBody);
      const read: NodeSavedRunRowRead = (namespace_name, key, material, missing) => {
        const target = {namespace_name, key};
        const header = point.observe_header(target);
        if (header === undefined) return missing;
        const row = point.read_exact_body(target, header);
        return material(row.key, ...row.revision, row.body);
      };
      const original = checked(runtime.clientReadJournalSavedRunOriginal(
        reference.namespaceId, reference.authorityScopeCid, reference.runDefinitionCid, read, inspect, authorized,
      ));
      if (typeof original !== 'object' || original === null) throw new TypeError('InvalidNodeSavedRunOriginal');
      return Object.freeze({stamp, original: original as NodeSavedRunSnapshot});
    });
  };
}

// Called inside the supplied Store's current write transaction. Returned
// revisions identify staged writes. Durable confirmation belongs to the
// original Common continuation after the physical transaction returns.
export function stageDeliveryStorageIntent(
  rows: Pick<JournalRecordRows, 'matchExact' | 'insert' | 'compareExchange'>,
  intent: DeliveryStorageIntent,
): readonly JournalWord64[] | undefined {
  const guards = intent.guards.map(({target, revision, body}) => ({
    key: {namespace: target.namespace_name, key: target.key},
    revision: journalNonnegativeI64(revision), body,
  }));
  if (!rows.matchExact(guards)) return undefined;
  return intent.mutations.map(({target, expected_revision, body}) => {
    const key = {namespace: target.namespace_name, key: target.key};
    const revision = expected_revision === undefined
      ? rows.insert(key, body) : rows.compareExchange(key, journalNonnegativeI64(expected_revision), body);
    return encodeJournalWord64(revision, 'i64');
  });
}

// Borrow the nominal Common plan inside the original Write. Throw on an
// incomplete visit so SQLite cannot acknowledge a partial successor.
export function stageSdkDeliveryStoragePlan(
  rows: Pick<JournalRecordRows, 'matchExact' | 'insert' | 'compareExchange'>,
  visit: StoragePlanVisit,
): undefined {
  if (visit(
    (namespace, key, low, high, body) =>
      rows.matchExact([{key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body}]),
    (namespace, key, compare, low, high, body) => {
      if (compare) rows.compareExchange({namespace, key}, journalNonnegativeI64([low, high]), body);
      else rows.insert({namespace, key}, body);
      return true;
    },
  ) !== true) throw new Error('SdkDeliveryStoragePlanRefused');
}

type DeliveryPlanReadRows = JournalReadRows & Pick<JournalRecordRows, 'matchExact'>;
type DeliveryPlanWriteRows = DeliveryPlanReadRows & Pick<JournalRecordRows, 'insert' | 'compareExchange'>;
type DeliveryPlanStore = ReturnType<typeof bindNodeJournalFactStore<DeliveryPlanReadRows, DeliveryPlanWriteRows>>;
type DeliveryPlanRead = ReturnType<typeof bindDeliveryStoragePoints>;
type DeliveryPlanCurrent = () => undefined;
type DeliveryPlanCheck = (read: DeliveryPlanRead, assertCurrent: DeliveryPlanCurrent) => boolean;
type PreparedDeliveryPlan = Readonly<{
  visit: StoragePlanVisit;
  validateStaged: DeliveryPlanCheck;
  observeCommitted: DeliveryPlanCheck;
}>;
type DeliveryPlanWriteOutcome =
  | Readonly<{kind: 'committed'; original: PreparedDeliveryPlan}>
  | Readonly<{kind: 'unknown'; original: PreparedDeliveryPlan; primary: unknown}>
  | Readonly<{kind: 'failed'; primary: unknown}>;

// The same nominal Common preparation owns both staged validation and a
// fresh semantic observation. Observing durable rows cannot replace an
// original uncertain COMMIT response or authorize another sink invocation.
export function createSdkDeliveryStorageWrite(
  store: DeliveryPlanStore,
  fundBody: FundJournalBody,
  prepare: (read: DeliveryPlanRead, assertCurrent: DeliveryPlanCurrent) => PreparedDeliveryPlan,
): Readonly<{write(): undefined; observeCommitted(): boolean}> {
  let started = false;
  let outcome: DeliveryPlanWriteOutcome | undefined;
  const assertCurrent = (rows: Pick<JournalRecordRows, 'matchExact'>) => () => {
    rows.matchExact([]);
    return undefined;
  };
  const observe = (original: PreparedDeliveryPlan, rows: DeliveryPlanReadRows) =>
    original.observeCommitted(bindDeliveryStoragePoints(rows, fundBody), assertCurrent(rows)) === true;
  return Object.freeze({
    write(): undefined {
      if (outcome?.kind === 'committed') return;
      if (outcome !== undefined) throw outcome.primary;
      if (started) throw new Error('SdkDeliveryStorageWriteActive');
      started = true;
      let staged: PreparedDeliveryPlan | undefined;
      let rollbackAcknowledged = false;
      try {
        const {result: original} = store.write(rows => {
          const current = assertCurrent(rows);
          const read = bindDeliveryStoragePoints(rows, fundBody);
          const original = prepare(read, current);
          stageSdkDeliveryStoragePlan(rows, original.visit);
          if (original.validateStaged(read, current) !== true) {
            throw new Error('SdkDeliveryStorageSuccessorRefused');
          }
          staged = original;
          return original;
        }, () => {
          rollbackAcknowledged = true;
          return undefined;
        });
        outcome = {kind: 'committed', original};
      } catch (primary) {
        // Losing the normal return also includes a refusal after COMMIT.
        // Only a fully validated original can be observed without replay.
        outcome = staged === undefined || rollbackAcknowledged
          ? {kind: 'failed', primary} : {kind: 'unknown', original: staged, primary};
        throw primary;
      }
    },
    observeCommitted(): boolean {
      const original = outcome;
      if (original === undefined) return false;
      if (original.kind === 'failed') throw original.primary;
      if (original.kind === 'committed') return store.read(rows => observe(original.original, rows));
      try {
        if (store[readOriginalAfterUncertainWrite](rows => observe(original.original, rows))) return true;
      } catch {
        // A refused Read leaves the original COMMIT outcome unresolved.
      }
      throw original.primary;
    },
  });
}

type Limits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type FrameLimits = Readonly<{maxBytes: number; maxRows: number; maxRowBytes: number;
  maxDepth: number; maxFrameBytes: number}>;
type Grant = Readonly<{principalId: string; purpose: string; dataCeilingCid: string;
  maxBytes: number; maxUses: number; expiresAt: string; authorizationContextCid: string}>;
type ResultGrant = Grant & Readonly<{resultNames: readonly string[]; formats: readonly string[];
  egressAdmissionCid: string}>;
type AttemptRequest = Readonly<{resultName: string; format: string; attemptId: string; requestedAt: string}>;
type OriginalDeliveryAttempt = Readonly<{kind: 'issued-delivery-attempt'}>;
type DeliveryFacts = Readonly<{index: unknown; manifest: unknown; grant: PublicationContract;
  attempt: PublicationContract; request: AttemptRequest; limits: Limits}>;
type IssuedDelivery = Readonly<{original: OriginalDeliveryAttempt; index: unknown;
  manifest: unknown; grant: unknown}>;
type DeliverySummary = Readonly<{byteCount: number; sha256: string}>;
type DeliveryRecord = Readonly<{state: string; confirmedByteCount: number; exposure: string;
  possibleUnconfirmedMaxBytes?: number; deliveredSha256?: string; receipt?: unknown;
  failureCid?: string; observedAt: string; cleanupOwnerCids: readonly string[]}>;

type CommonResultDeliveryBindings = {
  strategyBeginResultDelivery(serializer: unknown): unknown;
  strategyCancelDurableResultRowFrames(frames: unknown): void;
  strategyDeliveryRecordTransition(previous: unknown, next: unknown): boolean;
  strategyDeliveryResultDefinitionCid(manifest: unknown, attempt: unknown): unknown;
  strategyDeliverySuccessValid(attempt: unknown, receipt: unknown, record: unknown): boolean;
  strategyDescribeCommittedResult(
    index: unknown, manifest: unknown, resultName: string, bindings: readonly unknown[],
    definition: unknown, schemaWire: string, format: string, maxWireBytes: number, maxNodes: number,
    maxDepth: number,
  ): unknown;
  strategyDurableResultRowFrameGrowth(frames: unknown, bytes: number): unknown;
  strategyFeedDurableResultRowFrames(frames: unknown, chunk: Uint8Array): unknown;
  strategyFinishDurableResultRowFrames(frames: unknown): unknown;
  strategyFinishResultDelivery(serializer: unknown): unknown;
  strategyGrowDurableResultRowFrameBuffer(frames: unknown, bytes: number): unknown;
  strategyIssueDeliveryAttempt(
    index: unknown, manifest: unknown, grant: unknown, resultName: string, format: string,
    attemptId: string, requestedAt: string, maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyIssueDeliveryRecord(
    attempt: unknown, previous: unknown, state: string, confirmedByteCount: number, exposure: string,
    possibleUnconfirmedMaxBytes: number | undefined, deliveredSha256: string | undefined,
    receipt: unknown, failureCid: string | undefined, observedAt: string,
    cleanupOwnerCids: readonly string[], maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyPrepareResultDeliverySuccess(
    index: unknown, manifest: unknown, grant: unknown, attempt: unknown, streaming: unknown,
    confirmedBytes: number, deliveredSha256: string, observedAt: string,
    maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyIssueManifestReadGrant(
    index: unknown, manifest: unknown, principalId: string, purpose: string, dataCeilingCid: string,
    maxBytes: number, maxUses: number, expiresAt: string, authorizationContextCid: string,
    maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyIssueResultDeliveryReceipt(
    index: unknown, manifest: unknown, grant: unknown, attempt: unknown, deliveredByteCount: number,
    deliveredSha256: string, maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyIssueResultReadGrant(
    index: unknown, manifest: unknown, resultNames: readonly string[], formats: readonly string[],
    principalId: string, purpose: string, dataCeilingCid: string, maxBytes: number, maxUses: number,
    expiresAt: string, authorizationContextCid: string, egressAdmissionCid: string,
    maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyIssueResultRetentionExtension(
    base: unknown, availableUntil: string, admittedAt: string, maxWireBytes: number, maxNodes: number,
    maxDepth: number,
  ): unknown;
  strategyManifestReadGrantAllowsBytes(grant: unknown, byteCount: number): boolean;
  strategyManifestReadGrantValidAt(grant: unknown, observedAt: string): boolean;
  strategyManifestResultNames(
    manifest: unknown, maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyNextResultDeliveryRow(serializer: unknown, rowWire: string): unknown;
  strategyPrepareDurableResultRowFrames(
    maxBytes: number, maxRows: number, maxRowBytes: number, maxDepth: number, maxFrameBytes: number,
  ): unknown;
  strategyPrepareGrowingDurableResultRowFrames(
    maxBytes: number, maxRows: number, maxRowBytes: number, maxDepth: number, maxFrameBytes: number,
  ): unknown;
  strategyPrepareResultDeliverySerializer(
    format: string, schemaWire: string, fields: readonly string[], maxWireBytes: number,
    maxNodes: number, maxDepth: number,
  ): unknown;
  strategyResultMetadataRetentionState(retention: unknown, observedAt: string): unknown;
  strategyResultReadAvailability(
    manifest: unknown, resultName: string, retention: unknown, observedAt: string,
  ): unknown;
  strategyResultReadDefinitionCid(manifest: unknown, resultName: string): unknown;
  strategyResultReadExtendedAvailability(
    manifest: unknown, resultName: string, base: unknown, extension: unknown, observedAt: string,
  ): unknown;
  strategyResultReadGrantAllowsBytes(grant: unknown, byteCount: number): boolean;
  strategyResultReadGrantValidAt(grant: unknown, observedAt: string): boolean;
  strategyResultReadRetentionPolicyCid(manifest: unknown, resultName: string): unknown;
  strategyResultRetentionClockContractCid(retention: unknown): unknown;
  strategyResultSerializationContractCid(
    format: string, maxWireBytes: number, maxNodes: number, maxDepth: number,
  ): unknown;
  strategyTrustedClockNotBefore(previous: string | undefined, observedAt: string): boolean;
};

type PublicationPorts = Readonly<{
  token(contract: unknown): unknown;
  inspect(original: unknown, limits: Limits): PublicationContract;
  issuanceLimits(limits: Limits, label: string): Limits;
  captureContractLimits(limits: Limits, label: string): Limits;
  issuedDeliveryGrants: WeakMap<PublicationContract, Limits>;
  issuedDeliveryAttempts: WeakMap<PublicationContract, IssuedDelivery>;
  originalDeliveryAttempts: WeakMap<OriginalDeliveryAttempt, DeliveryFacts>;
}>;

// Keep the existing publication token and delivery identities with the same
// publication control instance. This object only implements its Result ports.
export function createResultDeliveryControls(moon: CommonResultDeliveryBindings, {
  token, inspect, issuanceLimits, captureContractLimits,
  issuedDeliveryGrants, issuedDeliveryAttempts, originalDeliveryAttempts,
}: PublicationPorts) {
  return {
    resultReadControls: {
      deliveryTransition(previous: unknown, next: unknown) {
        return moon.strategyDeliveryRecordTransition(
          previous === undefined ? undefined : token(previous),
          token(next),
        );
      },
      deliverySuccessValid(attempt: unknown, receipt: unknown, record: unknown) {
        return moon.strategyDeliverySuccessValid(
          token(attempt), token(receipt), token(record),
        );
      },
      resultSerializationContractCid(format: string, limits: Limits) {
        issuanceLimits(limits, 'Result serialization');
        return checked(moon.strategyResultSerializationContractCid(
          format,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        )) as string;
      },
      describeCommittedResult(index: unknown, manifest: unknown, resultName: string, bindings: readonly unknown[],
        definition: unknown, schemaWire: string, format: string, limits: Limits) {
        issuanceLimits(limits, 'Result description');
        return JSON.parse(checked(moon.strategyDescribeCommittedResult(
          token(index), token(manifest), resultName, bindings.map(token),
          token(definition), schemaWire, format, limits.maxWireBytes,
          limits.maxNodes, limits.maxDepth)) as string) as Omit<WireResultDescription, 'ref'>;
      },
      issueManifestReadGrant(index: unknown, manifest: unknown, grant: Grant, limits: Limits) {
        limits = captureContractLimits(limits, 'Manifest read grant');
        if (grant === null || typeof grant !== 'object') {
          throw new TypeError('Invalid Manifest read grant');
        }
        return inspect(checked(moon.strategyIssueManifestReadGrant(
          token(index),
          token(manifest),
          grant.principalId,
          grant.purpose,
          grant.dataCeilingCid,
          grant.maxBytes,
          grant.maxUses,
          grant.expiresAt,
          grant.authorizationContextCid,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        )), limits);
      },
      issueResultReadGrant(index: unknown, manifest: unknown, grant: ResultGrant, limits: Limits) {
        limits = captureContractLimits(limits, 'Result read grant');
        const bounds = Object.freeze({maxWireBytes: limits.maxWireBytes,
          maxNodes: limits.maxNodes, maxDepth: limits.maxDepth});
        if (grant === null || typeof grant !== 'object' ||
            !Array.isArray(grant.resultNames) ||
            !Array.isArray(grant.formats)) {
          throw new TypeError('Invalid Result read grant');
        }
        const result = inspect(checked(moon.strategyIssueResultReadGrant(
          token(index),
          token(manifest),
          grant.resultNames,
          grant.formats,
          grant.principalId,
          grant.purpose,
          grant.dataCeilingCid,
          grant.maxBytes,
          grant.maxUses,
          grant.expiresAt,
          grant.authorizationContextCid,
          grant.egressAdmissionCid,
          bounds.maxWireBytes,
          bounds.maxNodes,
          bounds.maxDepth,
        )), limits);
        issuedDeliveryGrants.set(result, bounds);
        return result;
      },
      issueDeliveryAttempt(index: unknown, manifest: unknown, grant: PublicationContract, attempt: AttemptRequest, limits: Limits) {
        limits = captureContractLimits(limits, 'Delivery Attempt');
        const bounds = Object.freeze({maxWireBytes: limits.maxWireBytes,
          maxNodes: limits.maxNodes, maxDepth: limits.maxDepth});
        if (attempt === null || typeof attempt !== 'object') {
          throw new TypeError('Invalid Delivery Attempt');
        }
        const result = inspect(checked(moon.strategyIssueDeliveryAttempt(
          token(index),
          token(manifest),
          token(grant),
          attempt.resultName,
          attempt.format,
          attempt.attemptId,
          attempt.requestedAt,
          bounds.maxWireBytes,
          bounds.maxNodes,
          bounds.maxDepth,
        )), limits);
        const original = Object.freeze({kind: 'issued-delivery-attempt'});
        const facts = Object.freeze({index, manifest, grant, attempt: result,
          request: Object.freeze({resultName: attempt.resultName, format: attempt.format,
            attemptId: attempt.attemptId, requestedAt: attempt.requestedAt}),
          limits: bounds});
        issuedDeliveryAttempts.set(result, {original,
          index: token(index), manifest: token(manifest), grant: token(grant)});
        originalDeliveryAttempts.set(original, facts);
        return result;
      },
      captureIssuedDeliveryAttempt(attempt: PublicationContract, index: unknown, manifest: unknown, grant: PublicationContract, limits: Limits) {
        token(attempt);
        const actualIndex = token(index), actualManifest = token(manifest), actualGrant = token(grant);
        const issued = issuedDeliveryAttempts.get(attempt);
        if (issued === undefined) return undefined;
        if (issued.index !== actualIndex || issued.manifest !== actualManifest || issued.grant !== actualGrant) {
          throw new TypeError('PublicationDeliveryOriginalMismatch');
        }
        issuanceLimits(limits, 'Delivery Attempt');
        const grantLimits = issuedDeliveryGrants.get(grant);
        const facts = originalDeliveryAttempts.get(issued.original);
        if (grantLimits === undefined || (['maxWireBytes', 'maxNodes', 'maxDepth'] as const).some(
          key => limits[key] !== grantLimits[key] || limits[key] !== facts!.limits[key])) return undefined;
        return issued.original;
      },
      readIssuedDeliveryAttempt(original: OriginalDeliveryAttempt) {
        const facts = originalDeliveryAttempts.get(original);
        if (facts === undefined) throw new TypeError('ForeignPublicationDeliveryOriginal');
        return facts;
      },
      deliveryResultDefinitionCid(manifest: unknown, attempt: unknown) {
        return checked(moon.strategyDeliveryResultDefinitionCid(
          token(manifest),
          token(attempt),
        )) as string;
      },
      resultReadRetentionPolicyCid(manifest: unknown, resultName: string) {
        if (typeof resultName !== 'string') {
          throw new TypeError('Invalid Result retention request');
        }
        return checked(moon.strategyResultReadRetentionPolicyCid(
          token(manifest), resultName,
        )) as string;
      },
      manifestResultNames(manifest: unknown, limits: Limits) {
        issuanceLimits(limits, 'Manifest Result inventory');
        const wire = checked(moon.strategyManifestResultNames(
          token(manifest),
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        ));
        let names: unknown;
        try { names = JSON.parse(wire as string); }
        catch (error) {
          throw new TypeError('Invalid Manifest Result inventory', {cause: error});
        }
        if (!Array.isArray(names)) {
          throw new TypeError('Invalid Manifest Result inventory');
        }
        return Object.freeze([...names]) as readonly string[];
      },
      resultReadDefinitionCid(manifest: unknown, resultName: string) {
        if (typeof resultName !== 'string') {
          throw new TypeError('Invalid Result definition request');
        }
        return checked(moon.strategyResultReadDefinitionCid(
          token(manifest), resultName,
        )) as string;
      },
    },
    resultRetentionControls: {
      resultReadAvailability(manifest: unknown, resultName: string, retention: unknown, observedAt: string) {
        if (typeof resultName !== 'string' || typeof observedAt !== 'string') {
          throw new TypeError('Invalid Result availability request');
        }
        return checked(moon.strategyResultReadAvailability(
          token(manifest), resultName, token(retention), observedAt,
        )) as string;
      },
      resultMetadataRetentionState(retention: unknown, observedAt: string) {
        if (typeof observedAt !== 'string') {
          throw new TypeError('Invalid Result metadata retention request');
        }
        return checked(moon.strategyResultMetadataRetentionState(
          token(retention), observedAt,
        )) as string;
      },
      issueResultRetentionExtension(
        base: unknown, availableUntil: string, admittedAt: string, limits: Limits,
      ) {
        limits = captureContractLimits(limits, 'Result retention extension');
        if (typeof availableUntil !== 'string' ||
            typeof admittedAt !== 'string') {
          throw new TypeError('Invalid Result retention extension');
        }
        return inspect(checked(moon.strategyIssueResultRetentionExtension(
          token(base),
          availableUntil,
          admittedAt,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        )), limits);
      },
      resultReadExtendedAvailability(
        manifest: unknown, resultName: string, base: unknown, extension: unknown, observedAt: string,
      ) {
        if (typeof resultName !== 'string' || typeof observedAt !== 'string') {
          throw new TypeError('Invalid extended Result availability request');
        }
        return checked(moon.strategyResultReadExtendedAvailability(
          token(manifest),
          resultName,
          token(base),
          token(extension),
          observedAt,
        )) as string;
      },
      resultRetentionClockContractCid(retention: unknown) {
        return checked(moon.strategyResultRetentionClockContractCid(
          token(retention),
        )) as string;
      },
      trustedClockNotBefore(previous: string | undefined, observedAt: string) {
        if (previous !== undefined && typeof previous !== 'string' ||
            typeof observedAt !== 'string') {
          return false;
        }
        return moon.strategyTrustedClockNotBefore(previous, observedAt);
      },
    },
    resultDeliveryControls: {
      resultReadGrantAllowsBytes(grant: unknown, byteCount: number) {
        if (!Number.isSafeInteger(byteCount) || byteCount < 0) return false;
        return moon.strategyResultReadGrantAllowsBytes(
          token(grant), byteCount,
        );
      },
      manifestReadGrantAllowsBytes(grant: unknown, byteCount: number) {
        if (!Number.isSafeInteger(byteCount) || byteCount < 0) return false;
        return moon.strategyManifestReadGrantAllowsBytes(
          token(grant), byteCount,
        );
      },
      manifestReadGrantValidAt(grant: unknown, observedAt: string) {
        if (typeof observedAt !== 'string') return false;
        return moon.strategyManifestReadGrantValidAt(
          token(grant), observedAt,
        );
      },
      resultReadGrantValidAt(grant: unknown, observedAt: string) {
        if (typeof observedAt !== 'string') return false;
        return moon.strategyResultReadGrantValidAt(
          token(grant), observedAt,
        );
      },
      issueResultDeliveryReceipt(index: unknown, manifest: unknown, grant: unknown, attempt: unknown, delivered: DeliverySummary,
        limits: Limits) {
        limits = captureContractLimits(limits, 'Result delivery receipt');
        if (delivered === null || typeof delivered !== 'object') {
          throw new TypeError('Invalid Result delivery receipt');
        }
        return inspect(checked(moon.strategyIssueResultDeliveryReceipt(
          token(index),
          token(manifest),
          token(grant),
          token(attempt),
          delivered.byteCount,
          delivered.sha256,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        )), limits);
      },
      issueDeliveryRecord(attempt: unknown, previous: unknown, update: DeliveryRecord, limits: Limits) {
        limits = captureContractLimits(limits, 'Delivery Record');
        if (update === null || typeof update !== 'object' ||
            !Array.isArray(update.cleanupOwnerCids)) {
          throw new TypeError('Invalid Delivery Record');
        }
        return inspect(checked(moon.strategyIssueDeliveryRecord(
          token(attempt),
          previous === undefined ? undefined : token(previous),
          update.state,
          update.confirmedByteCount,
          update.exposure,
          update.possibleUnconfirmedMaxBytes,
          update.deliveredSha256,
          update.receipt === undefined ? undefined : token(update.receipt),
          update.failureCid,
          update.observedAt,
          update.cleanupOwnerCids,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        )), limits);
      },
      prepareResultDeliverySuccess(index: unknown, manifest: unknown, grant: unknown, attempt: unknown,
        streaming: unknown, delivered: DeliverySummary, observedAt: string, limits: Limits) {
        limits = captureContractLimits(limits, 'Result delivery success');
        const result = checked(moon.strategyPrepareResultDeliverySuccess(
          token(index), token(manifest), token(grant), token(attempt), token(streaming),
          delivered.byteCount, delivered.sha256, observedAt,
          limits.maxWireBytes, limits.maxNodes, limits.maxDepth,
        ));
        if (!Array.isArray(result) || result.length !== 2) {
          throw new TypeError('Invalid Result delivery success');
        }
        return Object.freeze({receipt: inspect(result[0], limits), record: inspect(result[1], limits)});
      },
      prepareResultDeliverySerializer(format: string, schemaWire: string, fields: readonly string[], limits: Limits) {
        issuanceLimits(limits, 'Result delivery serializer');
        if (typeof schemaWire !== 'string' || !Array.isArray(fields)) {
          throw new TypeError('Invalid Result delivery serializer');
        }
        return checked(moon.strategyPrepareResultDeliverySerializer(
          format,
          schemaWire,
          fields,
          limits.maxWireBytes,
          limits.maxNodes,
          limits.maxDepth,
        ));
      },
      beginResultDelivery(serializer: unknown) {
        return checked(moon.strategyBeginResultDelivery(serializer)) as string;
      },
      nextResultDeliveryRow(serializer: unknown, rowWire: string) {
        if (typeof rowWire !== 'string') {
          throw new TypeError('Invalid Result delivery row');
        }
        return checked(moon.strategyNextResultDeliveryRow(serializer, rowWire)) as string;
      },
      finishResultDelivery(serializer: unknown) {
        return checked(moon.strategyFinishResultDelivery(serializer)) as string;
      },
      prepareDurableResultRowFrames(limits: FrameLimits) {
        if (limits === null || typeof limits !== 'object' ||
            !Number.isSafeInteger(limits.maxBytes) || limits.maxBytes < 0 ||
            !Number.isSafeInteger(limits.maxRows) || limits.maxRows < 0 ||
            !Number.isSafeInteger(limits.maxRowBytes) ||
            limits.maxRowBytes < 1 ||
            !Number.isSafeInteger(limits.maxDepth) || limits.maxDepth < 1 ||
            !Number.isSafeInteger(limits.maxFrameBytes) ||
            limits.maxFrameBytes < 1) {
          throw new TypeError('Invalid durable Result row-frame limits');
        }
        return checked(moon.strategyPrepareDurableResultRowFrames(
          limits.maxBytes,
          limits.maxRows,
          limits.maxRowBytes,
          limits.maxDepth,
          limits.maxFrameBytes,
        ));
      },
      prepareGrowingDurableResultRowFrames(limits: FrameLimits) {
        for (const name of ['maxBytes', 'maxRows', 'maxRowBytes', 'maxDepth', 'maxFrameBytes'] as const) {
          if (!Number.isSafeInteger(limits?.[name]) || limits[name] < 0 || limits[name] > 2147483647) {
            throw new TypeError('Invalid growing durable Result row-frame limits');
          }
        }
        return checked(moon.strategyPrepareGrowingDurableResultRowFrames(
          limits.maxBytes, limits.maxRows, limits.maxRowBytes, limits.maxDepth, limits.maxFrameBytes));
      },
      durableResultRowFrameGrowth(frames: unknown, bytes: number) {
        if (!Number.isSafeInteger(bytes) || bytes < 0 || bytes > 2147483647) {
          throw new TypeError('Invalid durable Result row-frame chunk');
        }
        return checked(moon.strategyDurableResultRowFrameGrowth(frames, bytes)) as number;
      },
      growDurableResultRowFrameBuffer(frames: unknown, bytes: number) {
        if (!Number.isSafeInteger(bytes) || bytes < 0 || bytes > 2147483647) {
          throw new TypeError('Invalid durable Result row-frame capacity');
        }
        return checked(moon.strategyGrowDurableResultRowFrameBuffer(frames, bytes));
      },
      feedDurableResultRowFrames(frames: unknown, chunk: Uint8Array) {
        if (!(chunk instanceof Uint8Array)) {
          throw new TypeError('Invalid durable Result row-frame chunk');
        }
        return checked(moon.strategyFeedDurableResultRowFrames(frames, chunk)) as readonly string[];
      },
      finishDurableResultRowFrames(frames: unknown) {
        const summary = checked(
          moon.strategyFinishDurableResultRowFrames(frames),
        );
        if (!Array.isArray(summary) || summary.length !== 2 ||
            summary.some(value => !Number.isSafeInteger(value) || value < 0)) {
          throw new TypeError('Invalid durable Result row-frame summary');
        }
        return Object.freeze({bytes: summary[0] as number, rows: summary[1] as number});
      },
      cancelDurableResultRowFrames(frames: unknown) {
        moon.strategyCancelDurableResultRowFrames(frames);
      },
    },
  };
}
