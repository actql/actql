import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {assertLocalSqliteCatalog, assertLocalSqliteStoreProfile, captureLocalSqliteStoreFormat,
  localSqliteFormatErrorCode, type LocalSqliteStoreFormatSelection} from './local-sqlite-format-inspection.mjs';
import {prepareLocalSqliteRecordRows, type LocalSqliteConnection} from './local-sqlite-record-rows.mjs';

export const localSqliteReadStampSql = 'PRAGMA main.data_version';
export type LocalSqliteFileIdentity = Readonly<{device: bigint; inode: bigint}>;
export type LocalSqliteConnectionIdentity = LocalSqliteFileIdentity & Readonly<{connection: object}>;
export type LocalSqliteReadStamp = LocalSqliteConnectionIdentity & Readonly<{dataVersionRaw: number}>;
export type LocalSqlitePhysicalOriginal = Readonly<{
  database: LocalSqliteConnection;
  identity: LocalSqliteConnectionIdentity;
  assertCurrent(): undefined;
}>;

type BorrowRows = ReturnType<typeof prepareLocalSqliteRecordRows>;
type ReadRows = ReturnType<BorrowRows['read']>;
type WriteRows = ReturnType<BorrowRows['write']>;
type OpenSelection = LocalSqliteStoreFormatSelection & Readonly<{physicalOriginal?: LocalSqlitePhysicalOriginal}> & (
  | Readonly<{kind: 'existing'}>
  | Readonly<{kind: 'fresh'; seed(rows: WriteRows): undefined}>
);

// The caller retains the admitted original connection and its close duty.
// Only an original fresh creation can install the catalog and selected seeds.
export function bindLocalSqliteStore(
  database: LocalSqliteConnection, assertCurrent: () => undefined, selection: OpenSelection,
) {
  const role = selection.role;
  const code = localSqliteFormatErrorCode(role);
  const formatMismatch = () => {throw Object.assign(new Error(code), {code});};
  const {catalog: format, profile} = captureLocalSqliteStoreFormat(role, selection.profile, formatMismatch);
  const original = selection.physicalOriginal;
  if (original !== undefined && original.database !== database) throw new Error('ForeignLocalSqlitePhysicalOriginal');
  const transaction = createSqliteTransaction(database, 'LocalSqliteStore');
  let scope: object | undefined;
  const current = (selected: object) => {
    if (scope !== selected) throw new Error('LocalSqliteStoreScopeUnavailable');
    if (assertCurrent() !== undefined || original?.assertCurrent() !== undefined) {
      throw new TypeError('LocalSqliteStoreCurrentMustBeSynchronous');
    }
    return selected;
  };
  function inScope<Result extends SynchronousRuntimeData>(
    run: (body: () => Result) => Result, body: (selected: object) => Result,
  ): Result {
    if (scope !== undefined) throw new Error('LocalSqliteStoreScopeActive');
    const selected = {};
    scope = selected;
    try {
      current(selected);
      return run(() => {
        current(selected);
        const value = body(selected);
        if (value !== null && (typeof value === 'object' || typeof value === 'function') &&
            Reflect.has(value, 'then')) throw new TypeError('LocalSqliteStoreBodyMustBeSynchronous');
        current(selected);
        return value;
      });
    } finally {
      scope = undefined;
    }
  }

  if (original?.assertCurrent() !== undefined) throw new TypeError('LocalSqliteStoreCurrentMustBeSynchronous');
  const dataVersion = original === undefined ? undefined : database.prepare(localSqliteReadStampSql);
  const borrow = selection.kind === 'fresh'
    ? inScope<BorrowRows>(transaction.run, selected => {
      if (database.prepare('PRAGMA main.application_id').get()?.application_id !== 0 ||
          database.prepare(format.readCatalog).get() !== undefined) formatMismatch();
      database.exec('PRAGMA main.application_id = ' + format.applicationId);
      for (const entry of format.catalog) database.exec(entry.ddl);
      const prepareRows = prepareLocalSqliteRecordRows(database, role);
      if (selection.seed(prepareRows.write(() => current(selected))) !== undefined) {
        throw new TypeError('LocalSqliteStoreSeedMustBeSynchronous');
      }
      assertLocalSqliteStoreProfile(database, profile, formatMismatch);
      return prepareRows;
    })
    : inScope<BorrowRows>(transaction.read, () => {
      assertLocalSqliteCatalog(database, formatMismatch, format);
      assertLocalSqliteStoreProfile(database, profile, formatMismatch);
      return prepareLocalSqliteRecordRows(database, role);
    });
  function inStampedScope<Rows, Result extends SynchronousRuntimeData>(
    run: (body: () => Result) => Result, lend: (currentScope: () => object) => Rows,
    body: (rows: Rows, stamp: LocalSqliteReadStamp) => Result,
  ): Result {
    if (original === undefined || dataVersion === undefined) throw new Error('LocalSqliteReadStampUnavailable');
    const result = inScope<Result>(run, selected => {
      const raw = dataVersion.get()?.data_version;
      // SQLite's OP_ReadCookie presents its 32-bit pager cookie as signed SQL INTEGER.
      if (typeof raw !== 'number' || !Number.isInteger(raw) || raw < -2_147_483_648 || raw > 2_147_483_647) {
        throw new Error('LocalSqliteReadStampUnavailable');
      }
      current(selected);
      const stamp = Object.freeze({...original.identity, dataVersionRaw: raw});
      return body(lend(() => current(selected)), stamp);
    });
    if (original.assertCurrent() !== undefined) throw new TypeError('LocalSqliteStoreCurrentMustBeSynchronous');
    return result;
  }
  return Object.freeze({
    physicalIdentity: original?.identity,
    readStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: ReadRows, stamp: LocalSqliteReadStamp) => Result,
    ): Result => inStampedScope(transaction.read, borrow.read, body),
    // Keep the stamp from the original Write transaction. A peer can commit
    // after this COMMIT but before control is returned to the caller.
    writeStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: WriteRows, beforeWrite: LocalSqliteReadStamp) => Result,
      observeRollback?: () => undefined,
    ): Result => {
      let rolledBack = false;
      try {
        return inStampedScope(
          action => transaction.run(action, () => {rolledBack = true;}), borrow.write, body);
      } catch (primary) {
        // The transaction is closed and its Write loan has been retired.
        // A changed original or failed callback cannot replace the primary.
        if (rolledBack && observeRollback !== undefined) {
          try {
            if (original!.assertCurrent() === undefined) observeRollback();
          } catch { /* Preserve the original failure. */ }
        }
        throw primary;
      }
    },
    read: <Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result): Result =>
      inScope<Result>(transaction.read, selected => body(borrow.read(() => current(selected)))),
    write: <Result extends SynchronousRuntimeData>(body: (rows: WriteRows) => Result): Result =>
      inScope<Result>(transaction.run, selected => body(borrow.write(() => current(selected)))),
  });
}
