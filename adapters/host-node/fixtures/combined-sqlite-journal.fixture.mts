import assert from 'node:assert/strict';
import {snapshotJournalConfiguration} from '../client-request-journal-format.mjs';
import {createJournalObservationConnection, createJournalPrimaryConnection}
  from '../client-request-journal-sql.mjs';

export type CombinedSqliteTestOptions = NonNullable<Parameters<typeof snapshotJournalConfiguration>[1]>;

export function openCombinedSqliteTestJournal(path: string, selected: CombinedSqliteTestOptions) {
  const configuration = snapshotJournalConfiguration(path, selected);
  const {maxDatabaseBytes, primarySqlLimits, primaryExecutionLimits, walFrames} = configuration;
  assert(maxDatabaseBytes !== undefined && primarySqlLimits && primaryExecutionLimits && walFrames);
  const primary = createJournalPrimaryConnection(path, configuration.primaryCurrent);
  let store: ReturnType<typeof primary.openStore>;
  try {
    store = primary.openStore({
      file: primary.selectFreshFile(), maxDatabaseBytes, limits: primarySqlLimits,
      executionLimits: primaryExecutionLimits, walFrames,
      selection: {role: 'combined', kind: 'fresh', profile: {maxReservations: 4n},
        seed(rows) { rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null}); }},
    });
  } catch (cause) {
    primary.close();
    throw cause;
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
