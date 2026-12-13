import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstatSync, readdirSync, readFileSync} from 'node:fs';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {inspectSqliteSnapshot} from '../host-common/sqlite-format-inspection.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';
import {boundedJournalWalFrames, createJournalObservationConnection, createJournalPrimaryConnection}
  from './client-request-journal-sql.mjs';

const options = Object.freeze({maxDatabaseBytes: 4194304,
  limits: {maxPreparedStatements: 256, maxSqlBytes: 8192, maxTotalSqlBytes: 262144},
  executionLimits: {maxParameters: 32, maxParameterBytes: 262144, maxResultRows: 128}});
const schemaReadLimits = {maxSchemaBytes: 65536, maxSchemaEntries: 128,
  maxSchemaPages: 256, maxWalFrames: 8192};
const catalogSql = localSqliteCombinedFormat.catalog.map(entry => entry.ddl).sort();
const profile = {maxReservations: 4n};
const current = () => {
  originalClientRequestJournalFacility.assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync);
  return undefined;
};
const snapshot = (directory: string) => readdirSync(directory).sort().map(name => ({name,
  sha256: createHash('sha256').update(readFileSync(join(directory, name))).digest('hex')}));
async function fixture() {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-own-schema-', label: 'selected combined Journal own-schema cold support',
  });
  return {scratch, directory: scratch.path, path: join(scratch.path, 'client.sqlite3')};
}

function openOriginal(path: string, kind: 'fresh' | 'existing', {observe = false, assertCurrent = current} = {}) {
  const primary = createJournalPrimaryConnection(path, assertCurrent);
  const walFrames = boundedJournalWalFrames(200000, 0, options.maxDatabaseBytes)!;
  const observation = createJournalObservationConnection(path, assertCurrent, assertCurrent, options.limits,
    options.executionLimits, walFrames, options.maxDatabaseBytes,
    () => ({prepareRequest: () => () => undefined, runId: () => undefined}));
  try {
    if (kind === 'fresh') {
      primary.openStore({...options, walFrames, file: primary.selectFreshFile(),
        selection: {role: 'combined', kind, profile,
          seed(rows) { rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null}); }}});
    } else {
      const stat = lstatSync(path, {bigint: true});
      primary.openStore({...options, walFrames, file: {device: stat.dev, inode: stat.ino},
        selection: {role: 'combined', kind, profile}, inspection: {
          maxSourceBytes: options.maxDatabaseBytes, schemaReadLimits, schemaSqlSupport: catalogSql,
          validateSource: () => true,
        }});
    }
    if (observe) observation.observationStorage();
    assert.notEqual(primary.physicalOriginal, undefined);
    assert.equal(observation.observationAttempted, observe);
    assert.equal(observation.observationDatabaseClosed, !observe);
  } finally {
    observation.closeObservationStorage();
    primary.close();
    assert.equal(primary.physicalOriginal, undefined);
    assert.equal(observation.observationDatabaseClosed, true);
  }
}

test('selected Journal reopens its own durable usage metadata without changing original bytes', async () => {
  const {scratch, directory, path} = await fixture();
  openOriginal(path, 'fresh');
  const before = snapshot(directory);
  openOriginal(path, 'existing');
  assert.deepEqual(snapshot(directory), before);
  scratch.passed();
});

test('selected own-DDL bytes cover the actual primary, Source and observation schema then cold reopen', async () => {
  const {scratch, directory, path} = await fixture();
  openOriginal(path, 'fresh', {observe: true});
  // Use the same isolated inspector; even a read-only SQLite open on the
  // original file could create WAL/SHM files.
  const actual = inspectSqliteSnapshot(path, original =>
    original.prepare('SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL')
      .all().map(row => row.sql as string).sort(), {maxSourceBytes: options.maxDatabaseBytes});
  assert.deepEqual(actual, catalogSql);
  const before = snapshot(directory);
  openOriginal(path, 'existing', {observe: true});
  assert.deepEqual(snapshot(directory), before);
  scratch.passed();
});

test('valid but unsupported extra schema refuses before cold native open and preserves original bytes', async () => {
  const {scratch, directory, path} = await fixture();
  openOriginal(path, 'fresh');
  const original = new DatabaseSync(path);
  try { original.exec('CREATE VIEW valid_external_view AS SELECT namespace FROM actql_records'); }
  finally { original.close(); }
  const before = snapshot(directory);
  const open = DatabaseSync.prototype.open;
  let nativeOpens = 0;
  DatabaseSync.prototype.open = function (this: DatabaseSync) {nativeOpens++; return Reflect.apply(open, this, []);};
  try {
    // Observe native opens here; the other cases check the unchanged
    // selected method table. This case isolates rejection by the inspector.
    assert.throws(() => openOriginal(path, 'existing', {assertCurrent: () => undefined}),
      {code: 'SqliteSchemaPreparationUnavailable'});
    assert.equal(nativeOpens, 0);
  } finally { DatabaseSync.prototype.open = open; }
  assert.deepEqual(snapshot(directory), before);
  scratch.passed();
});
