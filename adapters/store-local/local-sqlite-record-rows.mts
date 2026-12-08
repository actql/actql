import type {SQLOutputValue} from 'node:sqlite';
import type {NodeSqliteRecordBindings, NodeSqliteRecordLoan, NodeSqliteRecordWriteLoan}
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
type ReadTarget =
  | Readonly<{kind: 'key'; key: RecordKey}>
  | Readonly<{kind: 'after'; key: RecordKey}>
  | Readonly<{kind: 'singleton'; key: RecordKey}>;
type RecordHeader = Readonly<{key: string; revision: bigint; bodyBytes: bigint}>;
type ExactRecord = Readonly<{key: RecordKey; revision: bigint; body: Uint8Array}>;
type Capacity = Readonly<{bytes: bigint; objects: bigint}>;
type NamespaceUsage = Capacity & Readonly<{reservations: bigint}>;
type PublicationEvidenceInventory = Readonly<{rows: bigint; bodyBytes: bigint}>;
type StoreUsage = Readonly<{reservations: bigint}> & (
  | Readonly<{records: bigint; payloadBytes: bigint}>
  | Readonly<{records: null; payloadBytes: null}>
);

function requireOneChange(statement: LocalSqliteStatement, ...values: LocalSqliteOperand[]) {
  if (statement.run(...values).changes !== 1) throw new Error('LocalSqliteRecordWriteNotApplied');
}

function usageUnavailable(): never {
  throw new Error('LocalSqliteUsageUnavailable');
}

function nonnegative(value: unknown, fail = usageUnavailable): bigint {
  if (typeof value !== 'bigint' || value < 0n) return fail();
  return value;
}

export function prepareLocalSqliteStoreUsage(database: LocalSqlitePointConnection) {
  const statement = database.prepare(format.readStoreUsage);
  statement.setReadBigInts(true);
  return (singleton: bigint, fail = usageUnavailable): StoreUsage | undefined => {
    const row = statement.get(singleton);
    if (row === undefined) return undefined;
    const reservations = nonnegative(row.reservations, fail);
    return row.records === null && row.payload_bytes === null
      ? {reservations, records: null, payloadBytes: null}
      : {reservations, records: nonnegative(row.records, fail), payloadBytes: nonnegative(row.payload_bytes, fail)};
  };
}

// The caller owns the original connection and selects each physical transaction.
// Every operation requires that same connection and a live admitted scope.
export function prepareLocalSqliteRecordRows(
  database: LocalSqliteConnection, role?: LocalSqliteStoreRole,
  points?: NodeSqliteRecordBindings,
) {
  const observed = new WeakMap<RecordHeader,
    Readonly<{scope: object; kind: ReadTarget['kind']; namespace: string; key: string}>>();
  const loans = new WeakMap<object, Readonly<{currentScope(): object; write: boolean}>>();
  const current = (rows: object, writeRequested = false) => {
    const loan = loans.get(rows);
    if (loan === undefined) throw new Error('LocalSqliteStoreScopeUnavailable');
    const scope = loan.currentScope();
    if (database.isTransaction !== true) throw new Error('LocalSqliteRecordTransactionRequired');
    if (writeRequested && !loan.write) throw new Error('LocalSqliteStoreWriteScopeRequired');
    return scope;
  };
  const numberRows = (sql: string) => {
    const statement = database.prepare(sql);
    statement.setReadBigInts(true);
    return statement;
  };
  const observeRecord = points?.header ?? numberRows(format.observeRecord);
  const observeNextRecord = numberRows(format.observeNextRecord);
  let locateRunDefinition: LocalSqliteStatement | undefined;
  let readPublicationEvidence: LocalSqliteStatement | undefined;
  let observeSingletonRecord: LocalSqliteStatement | undefined;
  let copyExactSingletonRecord: LocalSqliteStatement | undefined;
  const copyExactRecord = points?.body ?? database.prepare(format.copyExactRecord);
  const copyExactNextRecord = database.prepare(format.copyExactNextRecord);
  const matchExactRecord = points?.exact ?? database.prepare(format.matchExactRecord);
  const insertRecord = database.prepare(format.insertRecord);
  const replaceRecord = database.prepare(format.replaceRecord);
  const insertRecordIfAbsent = database.prepare(format.insertRecordIfAbsent);
  const removeExactRecord = database.prepare(format.removeExactRecord);
  const readReservation = numberRows(format.readReservation);
  const readCapacityUsage = numberRows(format.readCapacityUsage);
  const readStoreUsage = prepareLocalSqliteStoreUsage(database);
  const insertStoreUsage = database.prepare(format.insertStoreUsage);
  const insertReservation = database.prepare(format.insertReservation);
  const updateReservation = database.prepare(format.replaceReservation);
  const deleteReservation = database.prepare(format.deleteReservation);
  const insertCapacityUsage = database.prepare(format.insertCapacityUsage);
  const updateCapacityUsage = database.prepare(format.replaceCapacityUsage);
  const deleteCapacityUsage = database.prepare(format.deleteCapacityUsage);
  const updateStoreUsage = database.prepare(format.replaceStoreUsage);
  const readClaim = numberRows(format.readClaim);
  const readLastClaim = numberRows(format.readLastClaim);
  const insertClaim = database.prepare(format.insertClaim);

  const retainHeader = (recordKey: unknown, revision: unknown, bodyBytes: unknown,
    scope: object, target: ReadTarget): RecordHeader => {
    if (typeof recordKey !== 'string' || typeof revision !== 'bigint' ||
        typeof bodyBytes !== 'bigint' || revision < 0n || bodyBytes < 0n) {
      throw new Error('LocalSqliteRecordHeaderUnavailable');
    }
    const header = Object.freeze({key: recordKey, revision, bodyBytes});
    observed.set(header, {scope, kind: target.kind, namespace: target.key.namespace, key: target.key.key});
    return header;
  };
  const methods = Object.freeze({
    recordLoan(): NodeSqliteRecordLoan {
      const loan = loans.get(this);
      if (points === undefined || loan === undefined) throw new Error('LocalSqliteStoreScopeUnavailable');
      return points.bind(loan.currentScope);
    },
    recordWriteLoan(): NodeSqliteRecordWriteLoan {
      const loan = loans.get(this);
      if (points === undefined || loan?.write !== true) throw new Error('LocalSqliteStoreWriteScopeRequired');
      return points.bindWrite(loan.currentScope, insertRecord, replaceRecord, insertRecordIfAbsent, removeExactRecord);
    },
    observe(target: ReadTarget): RecordHeader | undefined {
      const scope = current(this);
      if (target.kind === 'singleton') {
        observeSingletonRecord ??= numberRows(format.observeSingletonRecord);
        const {namespace, key} = target.key;
        const row = observeSingletonRecord.get(namespace, key);
        return row === undefined ? undefined : retainHeader(key, row.revision, row.body_bytes, scope, target);
      }
      const statement = target.kind === 'key' ? observeRecord : observeNextRecord;
      const row = statement.get(target.key.namespace, target.key.key);
      return row === undefined ? undefined : retainHeader(row.record_key, row.revision, row.body_bytes, scope, target);
    },
    observeRunDefinitionOwner(definitionCid: string): RecordHeader | undefined {
      const scope = current(this);
      locateRunDefinition ??= numberRows(format.readRunDefinitionOwner);
      const row = locateRunDefinition.get(definitionCid);
      if (row === undefined) return undefined;
      const key = row.record_key;
      if (typeof key !== 'string') throw new Error('LocalSqliteRecordHeaderUnavailable');
      return retainHeader(key, row.revision, row['length(body)'], scope, {kind: 'key', key: {namespace: 'client_runs', key}});
    },
    copyExact(target: ReadTarget, header: RecordHeader): Uint8Array {
      const scope = current(this);
      const {namespace, key} = target.key;
      const original = observed.get(header);
      if (original === undefined || original.scope !== scope || original.namespace !== namespace ||
          original.kind !== target.kind || original.key !== key) throw new Error('LocalSqliteRecordChanged');
      let row: LocalSqliteRow | undefined;
      if (target.kind === 'after') {
        row = copyExactNextRecord.get(namespace, key, header.key, header.revision, header.bodyBytes);
      } else if (key === header.key) {
        // The same Write may have inserted a sibling after taking this header.
        const copy = target.kind === 'singleton'
          ? (copyExactSingletonRecord ??= database.prepare(format.copyExactSingletonRecord)) : copyExactRecord;
        row = copy.get(namespace, key, header.revision, header.bodyBytes);
      }
      if (row === undefined || !(row.body instanceof Uint8Array)) throw new Error('LocalSqliteRecordChanged');
      return row.body;
    },
    matchExact(rows: readonly ExactRecord[]): boolean {
      current(this);
      for (const {key, revision, body} of rows) {
        if (matchExactRecord.get(key.namespace, key.key, revision, body) === undefined) return false;
      }
      return true;
    },
    insert(key: RecordKey, body: Uint8Array): bigint {
      current(this, true);
      requireOneChange(insertRecord, key.namespace, key.key, body);
      return 0n;
    },
    compareExchange(key: RecordKey, revision: bigint, body: Uint8Array): bigint {
      current(this, true);
      requireOneChange(replaceRecord, key.namespace, key.key, revision, body);
      return revision + 1n;
    },
    removeExact({key, revision, body}: ExactRecord): void {
      current(this, true);
      requireOneChange(removeExactRecord, key.namespace, key.key, revision, body);
    },
    reservation(key: RecordKey): Capacity | undefined {
      current(this);
      const row = readReservation.get(key.namespace, key.key);
      return row === undefined ? undefined :
        {bytes: nonnegative(row.reserved_bytes), objects: nonnegative(row.reserved_objects)};
    },
    namespaceUsage(namespace: string): NamespaceUsage | undefined {
      current(this);
      const row = readCapacityUsage.get(namespace);
      return row === undefined ? undefined : {
        reservations: nonnegative(row.reservations),
        bytes: nonnegative(row.reserved_bytes), objects: nonnegative(row.reserved_objects),
      };
    },
    storeUsage(singleton: bigint): StoreUsage | undefined {
      current(this);
      return readStoreUsage(singleton);
    },
    readPublicationEvidenceUsage(requestScope: string, limits: PublicationEvidenceInventory): PublicationEvidenceInventory {
      current(this, true);
      if (role !== 'publication' && role !== 'combined') throw new Error('LocalSqlitePublicationScopeRequired');
      if (typeof requestScope !== 'string' || requestScope.length === 0 ||
          typeof limits.rows !== 'bigint' || limits.rows <= 0n || limits.rows >= 0x7fff_ffff_ffff_ffffn ||
          typeof limits.bodyBytes !== 'bigint' || limits.bodyBytes <= 0n) return usageUnavailable();
      if (readPublicationEvidence === undefined) {
        readPublicationEvidence = numberRows(localSqlitePublicationFormat.readEvidenceForScope);
        readPublicationEvidence.setReturnArrays(true);
      }
      // One extra row discloses an overfull scope without reading the rest.
      const rows = readPublicationEvidence.all(requestScope, limits.rows + 1n);
      let bodyBytes = 0n;
      for (const row of rows) {
        if (!Array.isArray(row) || row.length !== 1) return usageUnavailable();
        const length = nonnegative(row[0]);
        if (length === 0n) return usageUnavailable();
        bodyBytes += length;
      }
      return {rows: BigInt(rows.length), bodyBytes};
    },
    insertReservation(key: RecordKey, next: Capacity): void {
      current(this, true);
      requireOneChange(insertReservation, key.namespace, key.key, next.bytes, next.objects);
    },
    replaceReservation(key: RecordKey, prior: Capacity, next: Capacity): void {
      current(this, true);
      requireOneChange(updateReservation, key.namespace, key.key, prior.bytes, prior.objects,
        next.bytes, next.objects);
    },
    removeReservation(key: RecordKey, prior: Capacity): void {
      current(this, true);
      requireOneChange(deleteReservation, key.namespace, key.key, prior.bytes, prior.objects);
    },
    insertNamespaceUsage(namespace: string, next: NamespaceUsage): void {
      current(this, true);
      requireOneChange(insertCapacityUsage, namespace, next.reservations, next.bytes, next.objects);
    },
    replaceNamespaceUsage(namespace: string, prior: NamespaceUsage, next: NamespaceUsage): void {
      current(this, true);
      requireOneChange(updateCapacityUsage, namespace, prior.reservations, prior.bytes, prior.objects,
        next.reservations, next.bytes, next.objects);
    },
    removeNamespaceUsage(namespace: string, prior: NamespaceUsage): void {
      current(this, true);
      requireOneChange(deleteCapacityUsage, namespace, prior.reservations, prior.bytes, prior.objects);
    },
    insertStoreUsage(singleton: bigint, next: StoreUsage): void {
      current(this, true);
      requireOneChange(insertStoreUsage, singleton, next.reservations, next.records, next.payloadBytes);
    },
    replaceStoreUsage(singleton: bigint, prior: StoreUsage, next: StoreUsage): void {
      current(this, true);
      requireOneChange(updateStoreUsage, singleton, prior.reservations, prior.records, prior.payloadBytes,
        next.reservations, next.records, next.payloadBytes);
    },
    claimOrdinal(key: RecordKey): bigint | undefined {
      current(this);
      const row = readClaim.get(key.namespace, key.key);
      return row === undefined ? undefined : nonnegative(row.ordinal);
    },
    lastClaimOrdinal(namespace: string): bigint | undefined {
      current(this);
      const row = readLastClaim.get(namespace);
      return row === undefined ? undefined : nonnegative(row.ordinal);
    },
    insertClaim(key: RecordKey, ordinal: bigint): void {
      current(this, true);
      requireOneChange(insertClaim, key.namespace, key.key, ordinal);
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
