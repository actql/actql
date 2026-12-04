import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {bindNodeSqliteScope,
  type BindNodeSqlitePointRead, type SqliteLoan} from '../host-common/sqlite-transaction.mjs';
import {localSqliteFormat} from './local-sqlite-format.generated.mjs';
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

const unchanged = () => undefined;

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
  const {scope, preparePublicationPoints} = bindNodeSqliteScope(database, assertCurrent, original === undefined ? unchanged :
    () => original.assertCurrent(), original !== undefined);
  function run<Result extends SynchronousRuntimeData>(
    write: boolean, sample: boolean, use: (loan: SqliteLoan, stamp: number) => Result,
    onRollback: () => void = unchanged,
  ): Result {
    let result!: Result;
    scope(write, sample, (loan, stamp) => {
      const value = use(loan, stamp);
      if (value !== null && (typeof value === 'object' || typeof value === 'function') &&
          Reflect.has(value, 'then')) throw new TypeError('LocalSqliteStoreBodyMustBeSynchronous');
      result = value;
      return undefined;
    }, onRollback);
    return result;
  }
  let points: ReturnType<typeof preparePublicationPoints> | undefined;
  const prepare = () => {
    if (role === 'publication') points = preparePublicationPoints(localSqliteFormat.observeRecord, localSqliteFormat.copyExactRecord);
    return prepareLocalSqliteRecordRows(database, role, points);
  };
  const borrow = selection.kind === 'fresh'
    ? run<BorrowRows>(true, false, loan => {
      if (database.prepare('PRAGMA main.application_id').get()?.application_id !== 0 ||
          database.prepare(format.readCatalog).get() !== undefined) formatMismatch();
      database.exec('PRAGMA main.application_id = ' + format.applicationId);
      for (const entry of format.catalog) database.exec(entry.ddl);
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
  const publication = points;
  const missingPoints = (): never => {throw new Error('PublicationPointReaderUnavailable');};
  const pointRead = publication === undefined ? () => missingPoints :
    (loan: SqliteLoan): BindNodeSqlitePointRead => (fund, observe) => publication.read(loan, fund, observe);
  const mark = (raw: number): LocalSqliteReadStamp => Object.freeze({...original!.identity, dataVersionRaw: raw});
  return Object.freeze({
    physicalIdentity: original?.identity,
    readStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: ReadRows, stamp: LocalSqliteReadStamp) => Result,
    ): Result => run(false, true, (loan, stamp) => body(borrow.read(loan), mark(stamp))),
    writeStamped: <Result extends SynchronousRuntimeData>(
      body: (rows: WriteRows, beforeWrite: LocalSqliteReadStamp) => Result,
      observeRollback?: () => undefined,
    ): Result => run(true, true, (loan, stamp) => body(borrow.write(loan), mark(stamp)),
      observeRollback === undefined ? undefined : () => {
        if (original!.assertCurrent() === undefined) observeRollback();
      }),
    read: <Result extends SynchronousRuntimeData>(body: (rows: ReadRows, readPoint: BindNodeSqlitePointRead) => Result): Result =>
      run(false, false, loan => body(borrow.read(loan), pointRead(loan))),
    write: <Result extends SynchronousRuntimeData>(body: (rows: WriteRows, readPoint: BindNodeSqlitePointRead) => Result): Result =>
      run(true, false, loan => body(borrow.write(loan), pointRead(loan))),
  });
}
