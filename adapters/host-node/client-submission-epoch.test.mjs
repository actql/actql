import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {issueNodeClientSubmissionEpoch} from './client-submission.mjs';
import {journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import {bindNodeSubmissionEpochCustody, installNodeSubmissionEpochIssuer} from './client-submission-epoch-store.mjs';

const authorityScopeCid = `sha256:${'a'.repeat(64)}`;
const otherAuthority = `sha256:${'b'.repeat(64)}`;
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

test('Node epoch issuance passes boolean authorization and rejects truthy non-booleans', async t => {
  const original = combinedEpoch(t);
  const epoch = await issueNodeClientSubmissionEpoch({
    moon,
    authorizedScope: () => ({authorityScopeCid, namespaceId: 'epoch-scope'}),
    journal: {
      issueSubmissionEpoch(fields, runtime) {
        assert.equal(fields.currentAuthorization, true);
        assert.equal(runtime, moon);
        return original.issue(fields);
      },
    },
  }, {principalId: 'epoch-user',
    connection: {mode: 'local', owner: 'local', durability: 'durable', consentRefs: [], runners: []}});
  assert.equal(original.verify(epoch).validity, 'admissible');
  for (const currentAuthorization of [false, 1, 'true', {}]) {
    assert.throws(() => original.issue({authorityScopeCid, currentAuthorization}),
      {code: 'ClientSubmissionEpochUnauthorized'});
  }
  assert.equal(original.count(), 1);
});
test('submission epoch authentication binds authority, interval and issuing Host', t => {
  const original = combinedEpoch(t);
  const other = combinedEpoch(t);
  const epoch = original.issue({authorityScopeCid, currentAuthorization: true});
  for (const changed of [
    {...epoch, authorityScopeCid: otherAuthority},
    {...epoch, epochNonce: 'c'.repeat(64)},
    {...epoch, notBefore: epoch.notBefore - 1},
    {...epoch, expiresAt: epoch.expiresAt + 1},
    {...epoch, authenticator: '0'.repeat(64)},
    {...epoch, notBefore: String(epoch.notBefore)},
    {...epoch, expiresAt: null},
    {...epoch, extra: 'unbound'},
    {...epoch, version: 'unknown'},
  ]) assert.throws(() => original.verify(changed),
    {code: 'ClientSubmissionEpochUnverifiable'});
  assert.throws(() => other.verify(epoch),
    {code: 'ClientSubmissionEpochUnverifiable'});
  assert.throws(() => original.verify(epoch, otherAuthority),
    {code: 'ClientSubmissionEpochScopeMismatch'});
});

function requestIdentity(epoch, nonce) {
  const parsed = moon.clientSubmissionEpoch(epoch.authorityScopeCid, epoch.epochNonce, epoch.notBefore, epoch.expiresAt);
  assert.ok(parsed);
  return moon.clientSubmissionRequestId(parsed, nonce);
}

test('submission epoch validation retains constant storage and exact nonce identity', async t => {
  const {databasePath, original} = await combinedEpochFile(t);
  const authorization = {authorityScopeCid, currentAuthorization: true};
  const first = original.issue(authorization);
  const second = original.issue(authorization);
  assert.equal(original.verify(first).validity, 'admissible');
  const identity = requestIdentity(first, 'original-request');
  assert.equal(typeof identity, 'string');
  original.database.close();
  const cold = new DatabaseSync(databasePath);
  try {
    const retained = original.reopen(cold);
    assert.equal(original.verifyRetained(retained, first).validity, 'admissible');
    assert.equal(original.verifyRetained(retained, second).validity, 'admissible');
    assert.equal(requestIdentity(first, 'original-request'), identity);
    assert.notEqual(requestIdentity(second, 'original-request'), identity);
    assert.notEqual(requestIdentity(first, 'another-request'), identity);
    assert.equal(requestIdentity(first, 'e\u0301'), undefined);
    assert.equal(cold.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_submission_epoch'").get().n, 1);
    assert.equal(cold.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get().n, 0);
  } finally {cold.close();}
});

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
