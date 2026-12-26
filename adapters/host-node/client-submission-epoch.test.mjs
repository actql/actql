import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import {bindNodeSubmissionEpochCustody, installNodeSubmissionEpochIssuer} from './client-submission-epoch-store.mjs';

const authorityScopeCid = `sha256:${'a'.repeat(64)}`;
const issuedAt = 1_800_000_000_000;

function combinedEpoch(t, databasePath = ':memory:') {
  const database = new DatabaseSync(databasePath);
  t.after(() => {if (database.isOpen) database.close();});
  const epoch = bindNodeSubmissionEpochCustody(moon);
  const profile = {maxReservations: 1n, epochAuthority: epoch.profile};
  const store = bindLocalSqliteStore(database, () => undefined, {
    role: 'combined', kind: 'fresh', profile,
    seed(rows) {
      const key = randomBytes(32);
      try {
        rows.insert({namespace: 'client_submission_epoch', key: 'authority'}, epoch.encode(key, BigInt(issuedAt)));
        rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
      } finally { key.fill(0); }
    },
  });
  const fundBody = bytes => journalNonnegativeI64(bytes) <= epoch.profile.maxBodyBytes;
  const issuer = installNodeSubmissionEpochIssuer(moon, {epoch, store},
    {fundBody, submissionEpochNow: () => issuedAt, submissionEpochTtlMs: 1000});
  const verify = (selected, candidate, scope = authorityScopeCid) =>
    selected.read(rows => epoch.withOriginal(rows, fundBody, authority =>
      epoch.selectClock(authority, JSON.stringify(candidate), scope, BigInt(issuedAt), undefined)));
  return Object.freeze({database, issue: issuer.issueSubmissionEpoch,
    reopen(db) {
      return bindLocalSqliteStore(db, () => undefined, {role: 'combined', kind: 'existing', profile});
    },
    verify: (candidate, scope) => verify(store, candidate, scope),
    verifyRetained: verify,
    count: () => database.prepare(`SELECT count(*) AS n FROM actql_records
      WHERE namespace = 'client_submission_epoch'`).get().n});
}

async function combinedEpochFile(t) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-epoch-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const databasePath = join(directory, 'client.sqlite3');
  return {databasePath, original: combinedEpoch(t, databasePath)};
}

test('submission epoch validation material is not reconstructed after loss', async t => {
  const {databasePath, original} = await combinedEpochFile(t);
  const epoch = original.issue({authorityScopeCid, currentAuthorization: true});
  original.database.exec("DELETE FROM actql_records WHERE namespace = 'client_submission_epoch'");
  assert.throws(() => original.verify(epoch), {message: 'ClientSubmissionEpochCustodyLost'});
  original.database.close();
  const before = await readFile(databasePath);
  const cold = new DatabaseSync(databasePath);
  try {
    assert.throws(() => original.reopen(cold), {code: 'UnknownSqliteJournalFormat'});
    assert.deepEqual(await readFile(databasePath), before);
  } finally {cold.close();}
});

for (const loss of ['key', 'schema']) {
  test(`partial submission epoch ${loss} is refused without rebuilding validation material`, async t => {
    const {databasePath, original} = await combinedEpochFile(t);
    original.issue({authorityScopeCid, currentAuthorization: true});
    if (loss === 'key') {
      original.database.exec(`UPDATE actql_records SET body = X'00'
        WHERE namespace = 'client_submission_epoch' AND record_key = 'authority'`);
    } else {
      original.database.exec('DROP INDEX actql_client_run_definition_unique');
    }
    original.database.close();
    const before = await readFile(databasePath);
    const cold = new DatabaseSync(databasePath);
    try {
      assert.throws(() => original.reopen(cold), {code: 'UnknownSqliteJournalFormat'});
      assert.deepEqual(await readFile(databasePath), before);
    } finally {cold.close();}
  });
}
