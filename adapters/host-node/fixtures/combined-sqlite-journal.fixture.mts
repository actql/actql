import assert from 'node:assert/strict';
import {lstatSync} from 'node:fs';
import {dirname} from 'node:path';
import {throwSqliteInitializationFailure} from '../../host-common/sqlite-transaction.mjs';
import {journalDirectoryEntries, snapshotJournalConfiguration} from '../client-request-journal-format.mjs';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';
import {createJournalObservationConnection, createJournalPrimaryConnection}
  from '../client-request-journal-sql.mjs';

export type CombinedSqliteTestOptions = NonNullable<Parameters<typeof snapshotJournalConfiguration>[1]>;

export function openCombinedSqliteTestJournal(path: string, selected: CombinedSqliteTestOptions,
  kind: 'fresh' | 'existing' = 'fresh') {
  const configuration = snapshotJournalConfiguration(path, {...selected,
    ...(selected.primarySchemaLimits === undefined ? {} :
      {primarySchemaSqlSupport: localSqliteCombinedFormat.catalog.map(entry => entry.ddl)})});
  const {maxDatabaseBytes, primarySqlLimits, primaryExecutionLimits, walFrames} = configuration;
  assert(maxDatabaseBytes !== undefined && primarySqlLimits && primaryExecutionLimits && walFrames);
  const {primaryDirectoryInspection, maxInspectionEntries} = configuration;
  const directory = dirname(path);
  const inspectEntries = () => journalDirectoryEntries(directory, maxInspectionEntries, primaryDirectoryInspection);
  const entries = primaryDirectoryInspection === undefined ? undefined : inspectEntries();
  const primary = createJournalPrimaryConnection(path, configuration.primaryCurrent);
  let store: ReturnType<typeof primary.openStore>;
  try {
    const extent = {maxDatabaseBytes, limits: primarySqlLimits, executionLimits: primaryExecutionLimits, walFrames};
    const profile = {maxReservations: 4n};
    if (kind === 'fresh') {
      store = primary.openStore({...extent, file: primary.selectFreshFile(),
        selection: {role: 'combined', kind, profile,
          seed(rows) { rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null}); }}});
    } else {
      const stat = lstatSync(path, {bigint: true});
      store = primary.openStore({...extent, file: {device: stat.dev, inode: stat.ino},
        selection: {role: 'combined', kind, profile}, inspection: {
          maxSourceBytes: configuration.inspectionBytes, schemaReadLimits: configuration.primarySchemaLimits,
          schemaSqlSupport: configuration.primarySchemaSqlSupport,
          temporaryDirectory: configuration.inspectionTemporaryDirectory,
          validateSource() {
            if (entries === undefined) return true;
            const after = inspectEntries();
            return after.length === entries.length && after.every((name, index) => name === entries[index]);
          },
          unavailableCode: 'ClientRequestJournalInspectionUnavailable',
        }});
    }
  } catch (cause) {
    throwSqliteInitializationFailure(primary, cause, 'client-request-journal');
  }
  const physical = primary.physicalOriginal;
  assert(physical);
  const observation = createJournalObservationConnection(path, physical.assertCurrent, physical.assertCurrent,
    primarySqlLimits, primaryExecutionLimits, walFrames, maxDatabaseBytes, () => ({prepareRequest: () => () => undefined}));
  return {
    primary, store, observation,
    close() {
      observation.closeObservationStorage();
      primary.close();
    },
  };
}
