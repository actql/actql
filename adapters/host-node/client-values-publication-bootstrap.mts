import {lstatSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {throwSqliteInitializationFailure} from '../host-common/sqlite-transaction.mjs';
import type {LocalSqliteFileIdentity} from '../store-local/local-sqlite-store.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {syncDirectory} from './client-request-journal-format.mjs';
import {boundedJournalWalFrames, createJournalPrimaryConnection, fail,
  snapshotPrimaryExecutionLimits, snapshotPrimarySqlLimits} from './client-request-journal-sql.mjs';

type Primary = ReturnType<typeof createJournalPrimaryConnection>;
type StoreOpen = Parameters<Primary['openStore']>[0];
type Inspection = NonNullable<StoreOpen['inspection']>;
type PhysicalSupport = Pick<StoreOpen, 'limits' | 'executionLimits' | 'maxDatabaseBytes'> &
  Pick<Inspection, 'maxSourceBytes' | 'schemaReadLimits' | 'temporaryDirectory'> &
  Readonly<{maxWalFrames: number}>;
const location = localSqlitePublicationFormat.storeLocation;
const catalog = Object.freeze(localSqlitePublicationFormat.catalog.map(entry => entry.ddl));
const profile = Object.freeze({maxReservations: BigInt(localSqliteFormat.ordinaryReservationLimit)});
type CleanupFailure = Readonly<{cleanupHandle?: Readonly<{retry(): Readonly<{pending: boolean}>}>}>;

// The ordinary installation retains this one child before entering SQLite.
// The actual Publisher takes its close duty only after acquisition returns.
export function prepareNodeValuesPublicationDatabase(root: string, kind: 'fresh' | 'retained',
  readInstallationRoot: () => LocalSqliteFileIdentity, assertOriginal: () => void,
  readSelectedResults: () => LocalSqliteFileIdentity | undefined = () => undefined) {
  const directory = join(root, location.resultsDirectory);
  const path = join(directory, location.publicationDatabaseFile);
  let primary: Primary | undefined, attempted = false;
  let failedOpen: CleanupFailure | undefined;
  function closePhysical(): undefined {
    if (primary !== undefined) {
      primary.close();
      primary = undefined;
    }
    return undefined;
  }
  function open(support: PhysicalSupport) {
    if (attempted) return fail('PublicationStoreOwnershipLost');
    attempted = true;
    assertOriginal();
    const installationRoot = readInstallationRoot();
    const {maxDatabaseBytes, maxWalFrames, maxSourceBytes, schemaReadLimits, temporaryDirectory} = support;
    const limits = snapshotPrimarySqlLimits(support.limits);
    const executionLimits = snapshotPrimaryExecutionLimits(support.executionLimits);
    if (limits === undefined || executionLimits === undefined ||
        !Number.isSafeInteger(maxDatabaseBytes) || maxDatabaseBytes <= 0 ||
        !Number.isSafeInteger(maxSourceBytes) || maxSourceBytes <= 0 ||
        !Number.isSafeInteger(maxWalFrames) || maxWalFrames <= 0) {
      return fail('PublicationStoreInspectionUnavailable');
    }
    const fresh = kind === 'fresh';
    const selectedResults = readSelectedResults();
    if (fresh && selectedResults === undefined) mkdirSync(directory, {mode: 0o700});
    const originalDirectory = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
    if (originalDirectory?.isDirectory() !== true || (selectedResults !== undefined &&
        (originalDirectory.dev !== selectedResults.device || originalDirectory.ino !== selectedResults.inode))) {
      return fail('UnknownPublicationStoreFormat');
    }
    const directoryMatches = () => {
      const observed = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
      return observed?.isDirectory() === true &&
        observed.dev === originalDirectory.dev && observed.ino === originalDirectory.ino;
    };
    const current = (): undefined => {
      assertOriginal();
      if (!directoryMatches()) return fail('LocalFileOriginalChanged');
      return undefined;
    };
    try {
      current();
      const original = lstatSync(path, {bigint: true, throwIfNoEntry: false});
      if (fresh ? original !== undefined : original?.isFile() !== true) {
        return fail('UnknownPublicationStoreFormat');
      }
      if (original !== undefined && original.size > BigInt(Math.min(maxSourceBytes, maxDatabaseBytes))) {
        return fail('PublicationStoreInspectionUnavailable');
      }
      const walFrames = boundedJournalWalFrames(maxWalFrames, Number(original?.size ?? 0n), maxDatabaseBytes);
      if (walFrames === undefined) return fail('PublicationStoreInspectionUnavailable');
      const options = {limits, executionLimits, maxDatabaseBytes, walFrames};
      primary = createJournalPrimaryConnection(path, current);
      const store = original === undefined
        ? primary.openStore({...options, file: primary.selectFreshFile(),
            selection: {role: 'publication', kind: 'fresh', profile, seed(rows) {
              rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
              return undefined;
            }}})
        : primary.openStore({...options, file: {device: original.dev, inode: original.ino},
            selection: {role: 'publication', kind: 'existing', profile},
            inspection: {maxSourceBytes, schemaReadLimits, schemaSqlSupport: catalog, temporaryDirectory,
              assertExclusiveSource: current, validateSource: directoryMatches,
              unavailableCode: 'PublicationStoreInspectionUnavailable'}});
      if (fresh) {
        syncDirectory(directory);
        syncDirectory(root);
      }
      current();
      const physical = primary.physicalOriginal;
      if (physical === undefined || physical.identity !== store.physicalIdentity) {
        return fail('LocalSqlitePhysicalConnectionUnavailable');
      }
      const observation = Object.freeze({installationRoot: Object.freeze({...installationRoot}),
        managedRoot: Object.freeze({device: originalDirectory.dev, inode: originalDirectory.ino}),
        database: physical.identity});
      return Object.freeze({store, observePhysical() {
        physical.assertCurrent();
        return observation;
      }, close: closePhysical});
    } catch (failure) {
      try {
        return throwSqliteInitializationFailure({close: closePhysical}, failure, 'publication-store');
      } catch (cleanup) {
        if (cleanup !== failure && primary !== undefined) failedOpen = cleanup as CleanupFailure;
        throw cleanup;
      }
    }
  }
  return Object.freeze({open, pending: () => primary !== undefined,
    resumeFailedClose() {
      if (primary !== undefined && failedOpen?.cleanupHandle?.retry().pending !== false) {
        throw failedOpen;
      }
      failedOpen = undefined;
    },
  });
}
