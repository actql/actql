import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindNodeSqliteScope,
  type ObserveSqliteCommitLoss, type SqliteLoan} from '../host-common/sqlite-transaction.mjs';
import {localSqliteCombinedFormat, localSqliteFormat} from './local-sqlite-format.generated.mjs';
import {assertLocalSqliteCatalog, assertLocalSqliteStoreProfile, captureLocalSqliteStoreFormat,
  localSqliteFormatErrorCode, type LocalSqliteStoreFormatSelection} from './local-sqlite-format-inspection.mjs';
import {prepareLocalSqliteRecordRows, type LocalSqliteConnection} from './local-sqlite-record-rows.mjs';
import {bindPublicationPhysicalObjects, publicationPhysicalRecoveryRequired} from './publication-physical-objects.mjs';
import {cidPattern, fail} from './publication-store-io.mjs';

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

const unchanged = () => undefined;

function requireSynchronousBody<Result extends SynchronousRuntimeData>(value: Result): Result {
  if (value !== null && (typeof value === 'object' || typeof value === 'function') &&
      Reflect.has(value, 'then')) throw new TypeError('LocalSqliteStoreBodyMustBeSynchronous');
  return value;
}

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
  const {scope, prepareRecordPoints} = bindNodeSqliteScope(database, assertCurrent, original === undefined ? unchanged :
    () => original.assertCurrent(), original !== undefined);
  function run<Result extends SynchronousRuntimeData>(
    write: boolean, sample: boolean, use: (loan: SqliteLoan, stamp: number) => Result,
    onRollback: () => void = unchanged, commitLost: ObserveSqliteCommitLoss = unchanged,
    recover = false,
  ): Result {
    let result!: Result;
    scope.run(write, sample, (loan, stamp) => {
      result = requireSynchronousBody(use(loan, stamp));
      return undefined;
    }, onRollback, commitLost, recover);
    return result;
  }
  const prepare = () => prepareLocalSqliteRecordRows(database, role, prepareRecordPoints(
    localSqliteFormat.observeRecord, localSqliteFormat.copyExactRecord, localSqliteFormat.matchExactRecord));
  const borrow = selection.kind === 'fresh'
    ? run<BorrowRows>(true, false, loan => {
      if (database.prepare('PRAGMA main.application_id').get()?.application_id !== 0 ||
          database.prepare(format.readCatalog).get() !== undefined) formatMismatch();
      database.exec('PRAGMA main.application_id = ' + format.applicationId);
      for (const entry of format.catalog) database.exec(entry.ddl);
      if (role === 'combined') database.exec(localSqliteCombinedFormat.seed);
      const prepareRows = prepare();
      if (selection.seed(prepareRows.write(loan)) !== undefined) {
        throw new TypeError('LocalSqliteStoreSeedMustBeSynchronous');
      }
      assertLocalSqliteStoreProfile(database, profile, formatMismatch);
      return prepareRows;
    })
    : run<BorrowRows>(false, false, () => {
      assertLocalSqliteCatalog(database, formatMismatch, format);
      assertLocalSqliteStoreProfile(database, profile, formatMismatch);
      return prepare();
    });
  const mark = (raw: number): LocalSqliteReadStamp => Object.freeze({...original!.identity, dataVersionRaw: raw});
  let physicalObjects: ReturnType<typeof bindPublicationPhysicalObjects> | undefined;
  function bindPhysicalObjects(maxEntries: number, maxWireBytes: number) {
    if (physicalObjects !== undefined || original === undefined) fail('DeliveryAttemptIndexBusy');
    const prepare = <Row extends object>(sql: string) => {
      const statement = database.prepare(sql);
      return {get: (...args: Parameters<typeof statement.get>) => statement.get(...args) as Row | undefined,
        run: (...args: Parameters<typeof statement.run>) => statement.run(...args),
        all: (...args: Parameters<typeof statement.all>) => statement.all(...args) as readonly Row[]};
    };
    const recovering = run(false, false, () => publicationPhysicalRecoveryRequired(sql => database.prepare(sql), fail));
    let unknown = false, usable = true, writing = false;
    const mutating = () => writing || database.isTransaction !== false;
    const retryOriginal = () => {
      original.assertCurrent();
      if (!usable || mutating()) fail('DeliveryAttemptIndexCleanupPending');
    };
    const requireOpen = () => {
      original.assertCurrent();
      if (physicalObjects?.sealing) fail('DeliveryAttemptIndexCleanupPending');
      if (mutating()) fail('DeliveryAttemptIndexBusy');
      if (unknown) fail('DeliveryAttemptIndexCommitOutcomeUnknown');
      if (!usable) fail('DeliveryAttemptIndexCleanupPending');
    };
    physicalObjects = bindPublicationPhysicalObjects({
      prepare, exec: sql => database.exec(sql), recovering, maxEntries, maxWireBytes, fail,
      cid: (value): value is string => typeof value === 'string' && cidPattern.test(value),
      transactions: {
        run(body) {
          if (writing) fail('DeliveryAttemptIndexCleanupPending');
          writing = true;
          try {
            return run(true, false, body, undefined, (_cause, connectionUsable) => {
              unknown = true;
              usable = connectionUsable;
            });
          } finally { writing = false; }
        },
        requireOpen, requireComplete: requireOpen, retryOriginal,
        settleUnknown() { unknown = false; },
        get unknown() { return unknown; },
        get connectionUsable() { return usable; },
      },
    });
    return physicalObjects;
  }
  return Object.freeze({
    physicalIdentity: original?.identity,
    bindPhysicalObjects: role === 'combined' ? bindPhysicalObjects : undefined,
    bindUnstampedWrite: scope.bindUnstampedWrite,
    bindModelResourceCutCheck: role === 'combined' ? (check: (rows: ReadRows) => undefined) => {
      scope.bindBeforeCommit(loan => check(borrow.read(loan)));
    } : undefined,
    readStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: ReadRows, stamp: LocalSqliteReadStamp) => Result,
      commitLost?: ObserveSqliteCommitLoss,
      recover?: boolean,
    ): Result => run(false, true, (loan, stamp) => body(borrow.read(loan), mark(stamp)), undefined, commitLost, recover),
    writeStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: WriteRows, beforeWrite: LocalSqliteReadStamp) => Result,
      observeRollback?: () => undefined,
    ): Result => run(true, true, (loan, stamp) => body(borrow.write(loan), mark(stamp)),
      observeRollback === undefined ? undefined : () => {
        if (original!.assertCurrent() === undefined) observeRollback();
      }),
    read: <Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result,
      commitLost?: ObserveSqliteCommitLoss): Result =>
      run(false, false, loan => body(borrow.read(loan)), undefined, commitLost),
    readCurrent: <Result extends SynchronousRuntimeData>(body: (rows: ReadRows) => Result,
      commitLost?: ObserveSqliteCommitLoss): Result => {
      let result!: Result;
      if (scope.borrowRead(loan => {
        result = requireSynchronousBody(body(borrow.read(loan)));
        return undefined;
      })) return result;
      return run(false, false, loan => body(borrow.read(loan)), undefined, commitLost);
    },
    write: <Result extends SynchronousRuntimeData>(body: (rows: WriteRows) => Result,
      commitLost?: ObserveSqliteCommitLoss): Result =>
      run(true, false, loan => body(borrow.write(loan)), undefined, commitLost),
    writeObserved: (body: (rows: WriteRows) => SynchronousRuntimeData,
      commitLost: ObserveSqliteCommitLoss = unchanged) => scope.observeWrite(loan => {
      requireSynchronousBody(body(borrow.write(loan)));
      return undefined;
    }, commitLost),
    confirmWrite: scope.confirmWrite,
  });
}
