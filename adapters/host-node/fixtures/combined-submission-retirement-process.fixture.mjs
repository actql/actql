import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {userInfo} from 'node:os';
import {observeCombinedSubmissionMaintenance} from './combined-submission-retirement.fixture.mjs';

const [directory, phase] = process.argv.slice(2);
const proof = join(directory, 'test-submission-refs.json');
const readOriginals = () => readFile(proof, 'utf8').then(JSON.parse);
const custody = observeCombinedSubmissionMaintenance();
let now = Date.now();
Date.now = () => now;
const sqlExec = DatabaseSync.prototype.exec;
let armed = false;
let replayWrites = 0;
let replaying = false;
const standalone = phase.startsWith("standalone-");
// The product captures the original method when it opens the connection.
DatabaseSync.prototype.exec = function (statement) {
  if (replaying && statement === 'BEGIN IMMEDIATE') replayWrites++;
  if (armed && statement === 'COMMIT' && this.prepare(
    "SELECT count(*) AS n FROM sqlite_schema WHERE type='table' AND name='actql_records'",
  ).get().n === 1 && this.prepare(
    "SELECT count(*) AS n FROM actql_records WHERE namespace='client_submitted_intent_retirement'",
  ).get().n === 1 && (standalone || this.prepare(
    "SELECT count(*) AS n FROM actql_records WHERE namespace='client_submission_restarts' AND record_key<>'issued'",
  ).get().n === 1)) {
    if (phase.endsWith('after')) Reflect.apply(sqlExec, this, [statement]);
    process.kill(process.pid, 'SIGKILL');
  }
  return Reflect.apply(sqlExec, this, [statement]);
};
const {connectEmbeddedLocal} = await import('../embedded-local.mjs');
const open = (root = directory) => connectEmbeddedLocal({mode: 'local', durability: 'durable', owner: 'local', installation: {directory: root}});
if (phase === 'corrupt') {
  await assert.rejects(open(), error => error.primaryFailure?.code === 'ClientSubmittedIntentCustodyLost');
  custody.close();
  console.log('combined Host refused an inconsistent submission inventory');
} else {
  const refs = phase === 'prepare' ? undefined : await readOriginals();
  if (refs) now = refs.now ?? refs.previous.epoch.expiresAt;
  const client = await open();
  try {
    if (phase === 'prepare') {
      const previous = client.newSubmission({nonce: 'old-combined-refusal'});
      await assert.rejects(client.startSource('SELECT missing AS n', {format: 'sql', submissionRef: previous}),
        {code: 'SubmissionNotAccepted'});
      assert.equal((await client.lookupSubmission(previous)).kind, 'not_accepted');
      await writeFile(proof, JSON.stringify({previous}), {flag: 'wx', mode: 0o600});
    } else if (phase === 'standalone-before' || phase === 'standalone-after') {
      armed = true;
      custody.retire(directory, refs.previous, now, 0n);
      assert.fail('the process must stop at the standalone SQLite COMMIT boundary');
    } else if (phase === 'before' || phase === 'after') {
      const {previous} = refs;
      const acknowledgement = 'possible_prior_execution_and_effects';
      const fresh = client.newSubmission({nonce: 'new-combined-restart'});
      assert.notDeepEqual(fresh, previous);
      await writeFile(proof, JSON.stringify({previous, fresh, acknowledgement}), {mode: 0o600});
      armed = true;
      await custody.restartAndRetire(directory, {previous, fresh, acknowledgement, expectedRevision: 0n,
        actorId: userInfo().username, now});
      assert.fail('the process must stop at the real SQLite COMMIT boundary');
    } else if (phase === 'retry-after') {
      const same = {...refs, expectedRevision: 0n, actorId: userInfo().username, now};
      replaying = true;
      try {
        assert.deepEqual(await custody.restartAndRetire(directory, same), {kind: 'retained'});
        const fresh = client.newSubmission({nonce: 'different-fresh-after-restart'});
        await assert.rejects(custody.restartAndRetire(directory, {...same, fresh}),
          {code: 'ClientSubmittedIntentCustodyLost'});
        await assert.rejects(custody.restartAndRetire(directory, {...same, sql: 'SELECT 2 AS n'}),
          {code: 'ClientSubmittedIntentCustodyLost'});
      } finally {
        replaying = false;
      }
      assert.equal(replayWrites, 0);
    } else if (phase === 'retire-only') {
      const {previous} = refs;
      assert.equal(custody.retire(directory, previous, now, 0n), true);
      assert.equal((await client.lookupSubmission(previous)).kind, 'unresolvable');
      const fresh = client.newSubmission({nonce: 'new-combined-refusal'});
      const acknowledgement = 'possible_prior_execution_and_effects';
      const unresolvedHistory = {submissionRef: previous, acknowledgement};
      await assert.rejects(client.startSource('SELECT missing AS n', {format: 'sql', submissionRef: fresh, unresolvedHistory}),
        {code: 'SubmissionNotAccepted'});
      assert.deepEqual((await client.lookupSubmission(fresh)).unresolvedHistory, unresolvedHistory);
      now = fresh.epoch.expiresAt;
      assert.equal(custody.retire(directory, fresh, now, 0n), true);
      assert.equal((await client.lookupSubmission(fresh)).kind, 'unresolvable');
      await writeFile(proof, JSON.stringify({previous, fresh, acknowledgement, now}), {mode: 0o600});
    } else if (phase === 'inspect-archived') {
      assert.equal((await client.lookupSubmission(refs.previous)).kind, 'unresolvable');
      assert.equal((await client.lookupSubmission(refs.fresh)).kind, 'unresolvable');
    } else if (phase === 'wrong-revision') {
      const {previous} = refs;
      assert.throws(() => custody.retire(directory, previous, now, 1n), {code: 'ClientSubmittedIntentRetirementConflict'});
      assert.equal((await client.lookupSubmission(previous)).kind, 'not_accepted');
      const fresh = client.newSubmission({nonce: 'cannot-retire-from-the-wire'});
      await assert.rejects(client.startSource('SELECT 1 AS n', {
        format: 'sql', submissionRef: fresh,
        unresolvedHistory: {submissionRef: previous, acknowledgement: 'possible_prior_execution_and_effects'},
      }), {code: 'SubmissionUnknown'});
      assert.equal((await client.lookupSubmission(previous)).kind, 'not_accepted');
    } else if (phase === 'wrong-owner') {
      const other = join(directory, 'foreign-host');
      const foreignClient = await open(other);
      try {
        assert.throws(() => custody.retire(other, refs.previous, now, 0n), {code: 'ClientSubmissionEpochUnverifiable'});
        assert.equal((await client.lookupSubmission(refs.previous)).kind, 'not_accepted');
      } finally {await foreignClient.close();}
    } else {
      const {previous, fresh, acknowledgement} = refs;
      assert.equal((await client.lookupSubmission(previous)).kind, phase.endsWith('before') ? 'not_accepted' : 'unresolvable');
      if (phase === 'inspect-after') {
        const retained = await client.lookupSubmission(fresh);
        assert.equal(retained.kind, 'preparing');
        assert.deepEqual(retained.unresolvedHistory, {submissionRef: previous, acknowledgement});
      }
    }
  } finally {
    await client.close();
    custody.close();
  }
}
