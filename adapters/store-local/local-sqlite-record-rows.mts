import type {SQLOutputValue} from 'node:sqlite';
import {bindNodeSqliteRecordPoints, bindNodeSqliteReservations, nodeSqliteConnectionRuntime, prepareNodeSqliteStoreUsage, type NodeSqliteCapacity,
  type NodeSqliteExactRecord, type NodeSqliteNamespaceUsage, type NodeSqliteReadTarget, type NodeSqliteRecordHeader,
  type NodeSqliteRecordLoan, type NodeSqliteRecordWriteLoan, type NodeSqliteStoreUsage}
  from '../host-common/sqlite-transaction.mjs';
import {localSqliteFormat as format, localSqlitePublicationFormat} from './local-sqlite-format.generated.mjs';
import type {LocalSqliteStoreRole} from './local-sqlite-format-inspection.mjs';

export type LocalSqliteOperand = string | number | bigint | null | Uint8Array;
type LocalSqliteRow = Record<string, SQLOutputValue>;
type LocalSqliteStatement = Readonly<{
  get(...values: LocalSqliteOperand[]): LocalSqliteRow | undefined;
  run(...values: LocalSqliteOperand[]): Readonly<{changes: number | bigint}>;
  all(...values: LocalSqliteOperand[]): readonly unknown[];
  setReadBigInts(enabled: boolean): void;
  setReturnArrays(enabled: boolean): void;
}>;
export type LocalSqliteConnection = Readonly<{
  isTransaction: unknown;
  prepare(sql: string): LocalSqliteStatement;
  exec(sql: string): void;
}>;

export type LocalSqlitePointConnection = Readonly<{
  prepare(sql: string): Pick<LocalSqliteStatement, 'get' | 'setReadBigInts'>;
}>;

// Only the generated Store SQL participates. Older Node releases require
// explicit "?N" keys, including when a slot occurs more than once or out of order.
const numberedParameterArity: Partial<Record<string, number>> = Object.create(null);
for (const sql of [...Object.values(format), ...Object.values(localSqlitePublicationFormat)]) {
  if (typeof sql !== 'string') continue;
  const slots = new Set<number>();
  for (const match of sql.matchAll(/\?(\d*)/gu)) slots.add(Number(match[1]));
  if (slots.size !== 0 && !slots.has(0) && Math.max(...slots) === slots.size) {
    numberedParameterArity[sql] = slots.size;
  }
}

export function localSqliteNativeArguments(sql: string, values: LocalSqliteOperand[]) {
  const arity = numberedParameterArity[sql];
  // Keep native handling of excess arguments and of SQL outside the catalog.
  if (arity === undefined || values.length > arity || values.length === 0) return values;
  const bindings: Record<string, LocalSqliteOperand> = {__proto__: null};
  for (let index = 0; index < values.length; index++) bindings[`?${index + 1}`] = values[index];
  return [bindings];
}

type RecordKey = Readonly<{namespace: string; key: string}>;
type ReadTarget = Readonly<{kind: NodeSqliteReadTarget; key: RecordKey}>;
type RecordHeader = NodeSqliteRecordHeader;
type ExactRecord = NodeSqliteExactRecord;
type Capacity = NodeSqliteCapacity;
type NamespaceUsage = NodeSqliteNamespaceUsage;
type PublicationEvidenceInventory = Readonly<{rows: bigint; bodyBytes: bigint}>;
type StoreUsage = NodeSqliteStoreUsage;

function usageUnavailable(): never {
  throw new Error('LocalSqliteUsageUnavailable');
}

export function prepareLocalSqliteStoreUsage(database: LocalSqlitePointConnection) {
  const read = prepareNodeSqliteStoreUsage(database);
  return (singleton: bigint, fail = usageUnavailable) => read(singleton, fail);
}

// The caller owns the original connection and selects each physical transaction.
// Every operation requires that same connection and a live admitted scope.
export function prepareLocalSqliteRecordRows(
  database: LocalSqliteConnection, role?: LocalSqliteStoreRole,
) {
  const points = bindNodeSqliteRecordPoints(database);
  const loans = new WeakMap<object, Readonly<{currentScope(): object; write: boolean}>>();
  const current = (rows: object, writeRequested = false) => {
    const loan = loans.get(rows);
    if (loan === undefined) throw new Error('LocalSqliteStoreScopeUnavailable');
    const scope = loan.currentScope();
    if (database.isTransaction !== true) throw new Error('LocalSqliteRecordTransactionRequired');
    if (writeRequested && !loan.write) throw new Error('LocalSqliteStoreWriteScopeRequired');
    return scope;
  };
  const runtime = nodeSqliteConnectionRuntime();
  const mutations = runtime.clientPrepareNodeSqliteStoreWrites(database, points);
  const capacity = bindNodeSqliteReservations(database);
  const metadata = runtime.clientPrepareNodeSqliteStoreMetadata(database, points, role === 'publication' || role === 'combined');

  const methods = Object.freeze({
    recordLoan(): NodeSqliteRecordLoan {
      const loan = loans.get(this);
      if (loan === undefined) throw new Error('LocalSqliteStoreScopeUnavailable');
      return points.bind(loan.currentScope);
    },
    recordWriteLoan(): NodeSqliteRecordWriteLoan {
      const loan = loans.get(this);
      if (loan?.write !== true) throw new Error('LocalSqliteStoreWriteScopeRequired');
      return mutations.bindLoan(loan.currentScope);
    },
    observe(target: ReadTarget): RecordHeader | undefined {
      const scope = current(this);
      const {namespace, key} = target.key;
      return points.observe(scope, namespace, key, target.kind);
    },
    observeRunDefinitionOwner(definitionCid: string): RecordHeader | undefined {
      const scope = current(this);
      return metadata.observeDefinition(scope, definitionCid);
    },
    copyExact(target: ReadTarget, header: RecordHeader): Uint8Array {
      const scope = current(this);
      const {namespace, key} = target.key;
      return points.copy(scope, namespace, key, target.kind, header);
    },
    matchExact(rows: readonly ExactRecord[]): boolean {
      current(this);
      return points.matchExact(rows);
    },
    insert(key: RecordKey, body: Uint8Array): bigint {
      current(this, true);
      return mutations.insert(key.namespace, key.key, body);
    },
    compareExchange(key: RecordKey, revision: bigint, body: Uint8Array): bigint {
      current(this, true);
      return mutations.replace(key.namespace, key.key, revision, body);
    },
    removeExact({key, revision, body}: ExactRecord): void {
      current(this, true);
      mutations.remove(key.namespace, key.key, revision, body);
    },
    reservation(key: RecordKey): Capacity | undefined {
      current(this);
      return capacity.reservation(key.namespace, key.key);
    },
    namespaceUsage(namespace: string): NamespaceUsage | undefined {
      current(this);
      return capacity.namespaceUsage(namespace);
    },
    storeUsage(singleton: bigint): StoreUsage | undefined {
      current(this);
      return capacity.storeUsage(singleton);
    },
    readPublicationEvidenceUsage(requestScope: string, limits: PublicationEvidenceInventory): PublicationEvidenceInventory {
      current(this, true);
      return metadata.readEvidence(requestScope, limits.rows, limits.bodyBytes);
    },
    insertReservation(key: RecordKey, next: Capacity): void {
      current(this, true);
      capacity.write('insertReservation', [key.namespace, key.key, next.bytes, next.objects]);
    },
    replaceReservation(key: RecordKey, prior: Capacity, next: Capacity): void {
      current(this, true);
      capacity.write('replaceReservation', [key.namespace, key.key, prior.bytes, prior.objects,
        next.bytes, next.objects]);
    },
    removeReservation(key: RecordKey, prior: Capacity): void {
      current(this, true);
      capacity.write('deleteReservation', [key.namespace, key.key, prior.bytes, prior.objects]);
    },
    insertNamespaceUsage(namespace: string, next: NamespaceUsage): void {
      current(this, true);
      capacity.write('insertNamespace', [namespace, next.reservations, next.bytes, next.objects]);
    },
    replaceNamespaceUsage(namespace: string, prior: NamespaceUsage, next: NamespaceUsage): void {
      current(this, true);
      capacity.write('replaceNamespace', [namespace, prior.reservations, prior.bytes, prior.objects,
        next.reservations, next.bytes, next.objects]);
    },
    removeNamespaceUsage(namespace: string, prior: NamespaceUsage): void {
      current(this, true);
      capacity.write('deleteNamespace', [namespace, prior.reservations, prior.bytes, prior.objects]);
    },
    insertStoreUsage(singleton: bigint, next: StoreUsage): void {
      current(this, true);
      capacity.write('insertStore', [singleton, next.reservations, next.records, next.payloadBytes]);
    },
    replaceStoreUsage(singleton: bigint, prior: StoreUsage, next: StoreUsage): void {
      current(this, true);
      capacity.write('replaceStore', [singleton, prior.reservations, prior.records, prior.payloadBytes,
        next.reservations, next.records, next.payloadBytes]);
    },
    advanceKeyedReservation(key: RecordKey, prior: Capacity | undefined, next: Capacity,
      maximum: bigint, fail: () => never): void {
      capacity.advanceKeyed(key.namespace, key.key, prior, next, maximum, () => {current(this, true);}, fail);
    },
    applyNamespaceUsage(namespace: string, prior: NamespaceUsage | undefined, next: NamespaceUsage): void {
      current(this, true);
      capacity.applyNamespace(namespace, prior, next);
    },
    claimOrdinal(key: RecordKey): bigint | undefined {
      current(this);
      return metadata.claim(key.namespace, key.key);
    },
    lastClaimOrdinal(namespace: string): bigint | undefined {
      current(this);
      return metadata.lastClaim(namespace);
    },
    insertClaim(key: RecordKey, ordinal: bigint): void {
      current(this, true);
      metadata.insertClaim(key.namespace, key.key, ordinal);
    },
  });
  const readMethods = Object.freeze({
    recordLoan: methods.recordLoan, observe: methods.observe, observeRunDefinitionOwner: methods.observeRunDefinitionOwner,
    copyExact: methods.copyExact, matchExact: methods.matchExact,
    reservation: methods.reservation, namespaceUsage: methods.namespaceUsage, storeUsage: methods.storeUsage,
    claimOrdinal: methods.claimOrdinal, lastClaimOrdinal: methods.lastClaimOrdinal,
  });
  function borrow<Methods extends object>(prototype: Methods, currentScope: () => object, write: boolean) {
    const rows: Methods = Object.create(prototype);
    loans.set(rows, {currentScope, write});
    return Object.freeze(rows);
  }
  return Object.freeze({
    read: (currentScope: () => object) => borrow(readMethods, currentScope, false),
    write: (currentScope: () => object) => borrow(methods, currentScope, true),
  });
}

export function bindLocalSqliteRecordRows(database: LocalSqliteConnection, currentScope: () => object) {
  return prepareLocalSqliteRecordRows(database).write(currentScope);
}
