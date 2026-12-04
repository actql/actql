// A failed operation and the usability of its connection are independent.
// The selected MoonBit SQLite owner supplies the physical outcome and usability.
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import type {LocalSqliteConnection} from '../store-local/local-sqlite-record-rows.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';

type TransactionDatabase = Readonly<{isTransaction: unknown; exec(sql: string): SynchronousRuntimeData}>;
export type SqliteLoan = () => object;
type StampedDatabase = TransactionDatabase & Readonly<{
  prepare(sql: string): Readonly<{get(): object | undefined}>;
}>;
type NodeSqliteScope = (write: boolean, stamped: boolean,
  use: (checkLoan: SqliteLoan, rawStamp: number) => undefined, rolledBack: () => void) => void;
export type NodeSqlitePointObservation = Readonly<{key: Readonly<{namespace: string; key: string}>}> &
  (Readonly<{kind: 'absent'}> | Readonly<{kind: 'present'; revision: bigint; body: Uint8Array}>);
export type NodeSqlitePointRead = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  missing: SynchronousRuntimeData, failed: SynchronousRuntimeData) => SynchronousRuntimeData;
export type BindNodeSqlitePointRead = (fund: (low: number, high: number) => boolean,
  observe?: (point: NodeSqlitePointObservation) => void) => NodeSqlitePointRead;
type NodeSqliteRuntime = Readonly<{
  clientBindSqliteTransaction(database: TransactionDatabase, prefix: string): Readonly<{
    run(write: boolean, action: () => void, observeRollback: () => void): void;
    assertUsable(): void;
    usable(): boolean;
  }>;
  clientBindNodeSqliteScope(database: StampedDatabase, current: () => undefined,
    physical: () => undefined, stamped: boolean): NodeSqliteScope;
  clientBindNodeSqlitePublicationPoints(database: StampedDatabase, headerSql: string, bodySql: string):
    Readonly<{header: ReturnType<LocalSqliteConnection['prepare']>; body: ReturnType<LocalSqliteConnection['prepare']>;
      read(loan: SqliteLoan, ...args: Parameters<BindNodeSqlitePointRead>): NodeSqlitePointRead}>;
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

export function bindNodeSqliteScope(database: StampedDatabase, current: () => undefined,
  physical: () => undefined, stamped: boolean) {
  const runtime = requireRuntime(runtimePath) as NodeSqliteRuntime;
  return {
    scope: runtime.clientBindNodeSqliteScope(database, current, physical, stamped),
    preparePublicationPoints: (header: string, body: string) =>
      runtime.clientBindNodeSqlitePublicationPoints(database, header, body),
  };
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
