// A failed operation and the usability of its connection are independent.
// The selected MoonBit SQLite owner supplies the physical outcome and usability.
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import type {DatabaseSync, SQLInputValue, SQLOutputValue} from 'node:sqlite';
import type {LocalSqliteConnection, LocalSqliteOperand, LocalSqlitePointConnection} from '../store-local/local-sqlite-record-rows.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';

type TransactionDatabase = Readonly<{isTransaction: unknown; exec(sql: string): SynchronousRuntimeData}>;
export type SqliteLoan = () => object;
type StampedDatabase = TransactionDatabase & Readonly<{
  prepare(sql: string): Readonly<{get(): object | undefined}>;
}>;
type ConnectionConfiguration = Pick<TransactionDatabase, 'exec'> & Pick<StampedDatabase, 'prepare'>;
type NodeJournalGeometry = Readonly<{page: number; pages: number}>;
type SqliteScopeBody = (checkLoan: SqliteLoan, rawStamp: number) => undefined;
export type ObserveSqliteCommitLoss = (cause: Error, connectionUsable: boolean) => void;
declare const sqliteWriteOutcome: unique symbol;
export interface NodeSqliteWriteOutcome {
  readonly [sqliteWriteOutcome]: true;
}
type NodeSqliteScope = Readonly<{
  run(write: boolean, stamped: boolean, use: SqliteScopeBody, rolledBack: () => void,
    commitLost: ObserveSqliteCommitLoss, recover?: boolean): void;
  borrowRead(use: (loan: SqliteLoan) => undefined): boolean;
  observeWrite(use: SqliteScopeBody, commitLost: ObserveSqliteCommitLoss): NodeSqliteWriteOutcome;
  confirmWrite(outcome: NodeSqliteWriteOutcome, observe: () => undefined): void;
  bindUnstampedWrite(invalidate: () => void): void;
  bindBeforeCommit(check: (loan: SqliteLoan) => undefined): void;
}>;
declare const nodeSqliteRecordLoan: unique symbol;
export interface NodeSqliteRecordLoan {
  readonly [nodeSqliteRecordLoan]: true;
}
declare const nodeSqliteRecordWriteLoan: unique symbol;
export interface NodeSqliteRecordWriteLoan {
  readonly [nodeSqliteRecordWriteLoan]: true;
}

type RecordStatement = ReturnType<LocalSqliteConnection['prepare']>;
export type NodeSqliteRecordHeader = Readonly<{key: string; revision: bigint; bodyBytes: bigint}>;
export type NodeSqliteReadTarget = 'key' | 'singleton' | 'after';
export type NodeSqliteExactRecord = Readonly<{
  key: Readonly<{namespace: string; key: string}>; revision: bigint; body: Uint8Array;
}>;
export type NodeSqliteCapacity = Readonly<{bytes: bigint; objects: bigint}>;
export type NodeSqliteNamespaceUsage = NodeSqliteCapacity & Readonly<{reservations: bigint}>;
export type NodeSqliteStoreUsage = Readonly<{reservations: bigint}> & (
  | Readonly<{records: bigint; payloadBytes: bigint}>
  | Readonly<{records: null; payloadBytes: null}>
);
type ReservationWrite = 'insertReservation' | 'replaceReservation' | 'deleteReservation' |
  'insertNamespace' | 'replaceNamespace' | 'deleteNamespace' | 'insertStore' | 'replaceStore';
type NodeSqliteReservationAccess = Readonly<{
  reservation(namespace: string, key: string): NodeSqliteCapacity | undefined;
  namespaceUsage(namespace: string): NodeSqliteNamespaceUsage | undefined;
  storeUsage(singleton: bigint): NodeSqliteStoreUsage | undefined;
  write(operation: ReservationWrite, operands: readonly (string | bigint | null)[]): void;
  advanceKeyed(namespace: string, key: string, prior: NodeSqliteCapacity | undefined, next: NodeSqliteCapacity,
    maximum: bigint, current: () => void, fail: () => never): void;
  applyNamespace(namespace: string, prior: NodeSqliteNamespaceUsage | undefined, next: NodeSqliteNamespaceUsage): void;
}>;
export type NodeSqliteRecordBindings = Readonly<{
  observe(scope: object, namespace: string, key: string, target: NodeSqliteReadTarget): NodeSqliteRecordHeader | undefined;
  copy(scope: object, namespace: string, key: string, target: NodeSqliteReadTarget, header: NodeSqliteRecordHeader): Uint8Array;
  remember(scope: object, namespace: string, key: string, revision: unknown, extent: unknown): NodeSqliteRecordHeader;
  matchExact(rows: readonly NodeSqliteExactRecord[]): boolean;
  bind(loan: SqliteLoan): NodeSqliteRecordLoan;
  bindWrite(loan: SqliteLoan, insert: RecordStatement, replace: RecordStatement,
    insertIfAbsent: RecordStatement, remove: RecordStatement): NodeSqliteRecordWriteLoan;
}>;
export type NodeStoreOwnerReceipt = Readonly<{identity: string; token: string}>;
type NodeStoreOwnerLease = Readonly<{
  current(): NodeStoreOwnerReceipt;
  priorStopped(identity: string, token: string): boolean;
  close(): boolean;
}>;
type LockStoreDirectory = (root: string) => () => boolean;
type NodeSqliteStoreWrites = Readonly<{
  bindLoan(loan: SqliteLoan): NodeSqliteRecordWriteLoan;
  insert(namespace: string, key: string, body: Uint8Array): bigint;
  replace(namespace: string, key: string, revision: bigint, body: Uint8Array): bigint;
  remove(namespace: string, key: string, revision: bigint, body: Uint8Array): void;
}>;
type NodeSqliteStoreMetadata = Readonly<{
  observeDefinition(scope: object, cid: string): NodeSqliteRecordHeader | undefined;
  claim(namespace: string, key: string): bigint | undefined;
  lastClaim(namespace: string): bigint | undefined;
  insertClaim(namespace: string, key: string, ordinal: bigint): void;
  readEvidence(scope: string, rows: bigint, bytes: bigint): Readonly<{rows: bigint; bodyBytes: bigint}>;
}>;
type PhysicalRow = Record<string, SQLOutputValue>;
type PhysicalStatement<Row extends object> = Readonly<{
  get(...args: SQLInputValue[]): Row | undefined;
  run(...args: SQLInputValue[]): Readonly<{changes: number | bigint}>;
  all(...args: SQLInputValue[]): readonly Row[];
}>;
type SqlitePhysicalStatements = Readonly<{
  prepare<Row extends object = PhysicalRow>(sql: string): PhysicalStatement<Row>;
  exec(sql: string): void;
}>;
type NodeSqliteRuntime = Readonly<{
  clientOpenNodeStoreOwnerLease(root: string, lockDirectory: LockStoreDirectory): NodeStoreOwnerLease;
  clientIsNodeStoreOwnerArtifact(name: string): boolean;
  clientAssertNodeStoreOwnerFormat(root: string): void;
  clientBindSqliteTransaction(database: TransactionDatabase, prefix: string): Readonly<{
    run(write: boolean, action: () => void, observeRollback: () => void): void;
    assertUsable(): void;
    usable(): boolean;
  }>;
  clientBindNodeSqliteScope(database: StampedDatabase, current: () => undefined,
    physical: () => undefined, stamped: boolean): NodeSqliteScope;
  clientBindNodeSqliteRecordPoints(database: StampedDatabase): NodeSqliteRecordBindings;
  clientPrepareNodeSqliteStoreWrites(database: LocalSqliteConnection, points: NodeSqliteRecordBindings): NodeSqliteStoreWrites;
  clientPrepareNodeSqliteStoreMetadata(database: LocalSqliteConnection, points: NodeSqliteRecordBindings,
    publication: boolean): NodeSqliteStoreMetadata;
  clientNodeSqliteBatchBlobSlots(sql: string): readonly number[];
  clientConfigureNodeLocalSqlite(database: ConnectionConfiguration, fresh: boolean): boolean;
  clientNodeJournalGeometry(database: ConnectionConfiguration, maxBytes: number,
    configureWal: (page: number) => void, fail: () => never): NodeJournalGeometry;
  clientNodeSelectJournalTemporaryStorage(database: ConnectionConfiguration): boolean;
  clientNodeBoundJournalPages(database: ConnectionConfiguration, pages: number): boolean;
  clientNodeConfigureObservationBusyTimeout(database: ConnectionConfiguration): void;
  clientCreateNodeJournalDatabase(path: string, closedOptions: boolean, primary: boolean): DatabaseSync;
  clientRetainSqliteInspectionFileClose(fd: number, close: (fd: number) => void): () => void;
  clientInitializeNodeSqliteCatalog(database: LocalSqliteConnection, role: string): boolean;
  clientBindSqlitePhysicalStatements(database: LocalSqliteConnection): SqlitePhysicalStatements;
  clientReadSqlitePublicationRecovery(read: (sql: string) => unknown): number;
  clientMatchNodeSqliteCatalog(database: LocalSqliteConnection, role: string): boolean;
  clientBindNodeSqliteNamedArguments(database: LocalSqliteConnection,
    bindings: (sql: string, operands: LocalSqliteOperand[]) => unknown[]): LocalSqlitePointConnection;
  clientMatchNodeSqliteExactRows(database: LocalSqlitePointConnection, rows: readonly NodeSqliteExactRecord[]): boolean;
  clientReadNodeSqliteSingleton(database: LocalSqlitePointConnection, namespace: string, key: string,
    maxBodyBytes: bigint, admit: (revision: bigint, bytes: bigint) => boolean, fail: () => never): Uint8Array;
  clientBindNodeSqliteReservations(database: LocalSqliteConnection): NodeSqliteReservationAccess;
  clientPrepareNodeSqliteStoreUsage(database: LocalSqlitePointConnection):
    (singleton: bigint, fail: () => never) => NodeSqliteStoreUsage | undefined;
}>;
type Close = () => unknown;
type CleanupIssue = Readonly<{owner: string; error: unknown}>;
type CleanupStatus = Readonly<{pending: boolean; owners: readonly string[]; errors: readonly CleanupIssue[]}>;
type InitializationFailure = Error & {
  code: string; primaryFailure: unknown; cleanupPending: boolean;
  cleanupErrors?: readonly CleanupIssue[];
  cleanupHandle?: Readonly<{status(): CleanupStatus; retry(): CleanupStatus}>;
};

const requireRuntime = createRequire(import.meta.url);
const runtimePath = fileURLToPath(new URL(
  '../../_build/js/release/build/platform_node/sqlite_scope/sqlite_scope.js', import.meta.url));
const unchanged = () => undefined;
let ownerRuntime: NodeSqliteRuntime | undefined;

export function openNodeStoreOwnerLease(root: string, lockDirectory: LockStoreDirectory) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientOpenNodeStoreOwnerLease(root, lockDirectory);
}

export function assertNodeStoreOwnerFormat(root: string) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  ownerRuntime.clientAssertNodeStoreOwnerFormat(root);
}

export function isNodeStoreOwnerArtifact(name: string) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientIsNodeStoreOwnerArtifact(name);
}

export function bindNodeSqliteScope(database: StampedDatabase, current: () => undefined,
  physical: () => undefined, stamped: boolean) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientBindNodeSqliteScope(database, current, physical, stamped);
}

export function bindNodeSqliteRecordPoints(database: StampedDatabase) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientBindNodeSqliteRecordPoints(database);
}

export function matchNodeSqliteExactRows(database: LocalSqlitePointConnection, rows: readonly NodeSqliteExactRecord[]) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientMatchNodeSqliteExactRows(database, rows);
}

export function nodeSqliteBatchBlobSlots(sql: string): readonly number[] {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientNodeSqliteBatchBlobSlots(sql);
}

export function readNodeSqliteSingleton(database: LocalSqlitePointConnection, namespace: string, key: string,
  maxBodyBytes: bigint, admit: (revision: bigint, bytes: bigint) => boolean, fail: () => never) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientReadNodeSqliteSingleton(database, namespace, key, maxBodyBytes, admit, fail);
}

export function nodeSqliteConnectionRuntime() {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime;
}

export function bindNodeSqliteReservations(database: LocalSqliteConnection) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientBindNodeSqliteReservations(database);
}

export function prepareNodeSqliteStoreUsage(database: LocalSqlitePointConnection) {
  ownerRuntime ??= requireRuntime(runtimePath) as NodeSqliteRuntime;
  return ownerRuntime.clientPrepareNodeSqliteStoreUsage(database);
}

export function createSqliteTransaction(database: TransactionDatabase, prefix: string) {
  const {clientBindSqliteTransaction} = requireRuntime(runtimePath) as NodeSqliteRuntime;
  const owner = clientBindSqliteTransaction(database, prefix);
  function run<Result extends SynchronousRuntimeData>(write: boolean, body: () => Result,
    observeRollback: () => void = unchanged): Result {
    let result!: Result;
    owner.run(write, () => {result = body();}, observeRollback);
    return result;
  }
  return Object.freeze({
    run: <Result extends SynchronousRuntimeData>(body: () => Result, observeRollback?: () => void) =>
      run(true, body, observeRollback),
    read: <Result extends SynchronousRuntimeData>(body: () => Result) => run(false, body),
    assertUsable: owner.assertUsable,
    get connectionUsable() {return owner.usable();},
  });
}

// A constructor cannot return its database owner after a failed close.
// Keep the transaction failure and expose a retryable cleanup owner instead.
export function throwSqliteInitializationFailure(database: Readonly<{close: unknown}>, primaryFailure: unknown,
  owner: string): never {
  let originalClose: Close | undefined;
  const close = () => {
    if (originalClose === undefined) {
      const selected = database.close;
      if (typeof selected !== 'function') {
        throw new TypeError('SqliteInitializationCloseUnavailable');
      }
      originalClose = selected as Close;
    }
    const observation = Reflect.apply(originalClose, database, []);
    if (observation !== undefined) {
      throw new TypeError('SqliteInitializationClosePending', {cause: observation});
    }
  };
  try { close(); }
  catch (closeFailure) {
    const first = Object.freeze({owner, error: closeFailure});
    let latest = first;
    let pending = true, closing = false;
    const failure: InitializationFailure = Object.assign(new Error(
      'SqliteJournalInitializationCleanupPending',
      {cause: primaryFailure}), {
      code: 'SqliteJournalInitializationCleanupPending',
      primaryFailure, cleanupPending: true,
    });
    const status = () => Object.freeze({pending,
      owners: Object.freeze(pending ? [owner] : []),
      errors: Object.freeze(first === latest ? [first] : [first, latest])});
    const retry = () => {
      // Reentry can observe this original close flight, not start another.
      if (closing) return status();
      if (pending) {
        closing = true;
        try {
          close();
          pending = false;
        } catch (error) {
          latest = Object.freeze({owner, error});
        } finally { closing = false; }
      }
      failure.cleanupPending = pending;
      failure.cleanupErrors = status().errors;
      return status();
    };
    failure.cleanupErrors = status().errors;
    failure.cleanupHandle = Object.freeze({status, retry});
    throw failure;
  }
  throw primaryFailure;
}
