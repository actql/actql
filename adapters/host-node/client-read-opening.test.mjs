import assert from 'node:assert/strict';
import test from 'node:test';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {openReadOpeningFixture, connectOpeningHost, openingProgram} from './client-read-opening.fixture.mjs';

async function attempts(directory) {
  // Observe the actual durable START metadata independently of the SDK lookup.
  // A read-only open cannot invent an absent database; inspect every attempt,
  // without filtering pending states or falling back to obsolete alias files.
  const database = new DatabaseSync(join(directory, 'publication', 'delivery-attempts.sqlite3'),
    {readOnly: true, allowExtension: false});
  try {
    return database.prepare('SELECT attempt_cid, attempt_wire FROM attempts ORDER BY attempt_cid').all()
      .map(row => {
        assert.match(row.attempt_cid, /^sha256:[0-9a-f]{64}$/u);
        return {name: row.attempt_cid.slice('sha256:'.length), wire: row.attempt_wire};
      });
  } finally {database.close();}
}

async function observeInstalledOpening(directory, input, name) {
  const output = join(directory, name);
  let raw;
  try {
    raw = execFileSync(process.execPath,
      [fileURLToPath(new URL('./client-read-opening-installed.fixture.mjs', import.meta.url)),
        JSON.stringify({directory, ...input, output})],
      {timeout: 15000, stdio: 'pipe', encoding: 'utf8'});
  } catch (cause) {
    await writeFile(output + '.log', String(cause.stderr ?? ''));
    throw cause;
  }
  await writeFile(output + '.log', raw);
  return JSON.parse(await readFile(output, 'utf8'));
}

for (const entrance of ['local', 'https']) {
  for (const phase of ['before-commit', 'after-commit']) {
    test(`${entrance}: opening reply lost ${phase} is looked up without reopening or consuming another grant`,
      {timeout: 20000}, async () => {
        const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-read-opening-', label: `${entrance} ${phase}`});
        const directory = scratch.path;
        execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
          '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
          '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, stdio: 'ignore'});
        const original = await observeInstalledOpening(directory, {entrance, phase}, 'original.json');
        const expectedAttempts = phase === 'after-commit' ? 2 : 1;
        assert.equal(original.admissions.rows.length, expectedAttempts, '[check-mutation:read-opening-no-retry]');
        assert.deepEqual(original.counters, {lost: 1, readers: 1, physicalStarts: 1}, '[check-mutation:read-opening-no-retry]');
        const restored = await observeInstalledOpening(directory, {entrance, phase,
          ref: original.ref, attemptId: original.attemptId}, 'restart.json');
        assert.deepEqual(restored.ref, original.ref);
        assert.equal(restored.status, 'succeeded');
        assert.deepEqual(restored.first, original.observed);
        assert.deepEqual(restored.second, original.observed);
        assert.deepEqual(restored.admissions, original.admissions);
        assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
        console.log('READ_OPENING_EVIDENCE', JSON.stringify({entrance, phase, ref: original.ref,
          attemptId: original.attemptId, expectedAttempts, lookup: original.observed.kind,
          readers: original.counters.readers, restart: restored.counters}));
        scratch.passed();
      });
  }
}

// The same actual published Program and physical Store exercise receipt
// durability. These two-row cases do not establish the later 121-row Run.
for (const entrance of ['local', 'https']) {
  for (const completion of ['commit', 'fail']) {
    test(`${entrance}: published Run read waits for durable receipt record (${completion})`,
      {timeout: 20000}, async () => {
        const scratch = await createOwnedScratch({parent: tmpdir(),
          prefix: 'actql-read-completion-', label: `${entrance} ${completion}`});
        const directory = scratch.path;
        execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
          '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
          '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
        {cwd: directory, stdio: 'ignore'});
        const fixture = await openReadOpeningFixture(directory);
        const host = await connectOpeningHost(fixture, entrance, directory);
        let entered, release, ref, attemptId, observed;
        let recordUnavailable = completion === 'fail';
        let pendingRecordState, closeRetryConfirmed = false;
        const reached = new Promise(resolve => {entered = resolve;});
        const gate = new Promise(resolve => {release = resolve;});
        fixture.beforeSuccessRecord(async () => {
          entered(); await gate;
          if (recordUnavailable) throw new Error('InjectedReceiptRecordFailure');
        });
        try {
          const run = await host.client.start(openingProgram,
            {submissionRef: host.client.newSubmission({nonce: 'completion-run'})});
          ref = run.ref;
          assert.equal((await run.status()).status, 'succeeded');
          const result = run.result('answer');
          const reader = result.rows();
          attemptId = reader.attemptId;
          const iterator = reader[Symbol.asyncIterator]();
          try {
            assert.deepEqual(await iterator.next(), {done: false, value: {id: 1}});
            assert.deepEqual(await iterator.next(), {done: false, value: {id: 2}});
            await reached;
            const pending = await result.deliveryAttempt(attemptId);
            assert.equal(pending.kind, 'found');
            assert.equal(pending.record.state, 'streaming');
            assert.equal(pending.hostReleaseReceipt, null);
            assert.equal(reader.state(), 'prefix');
            const final = iterator.next();
            release();
            if (completion === 'commit') {
              assert.deepEqual(await final, {done: true, value: undefined});
              assert.equal(reader.state(), 'complete');
            } else {
              await assert.rejects(final, error => error.attemptId === attemptId && error.rowsYielded === 2);
              assert.equal(reader.state(), 'prefix');
            }
          } finally {release(); await iterator.return();}
          await host.settled();
          observed = await result.deliveryAttempt(attemptId);
          assert.equal(observed.record.state, completion === 'commit' ? 'succeeded' : 'streaming');
          assert.equal(observed.hostReleaseReceipt === null, completion === 'fail');
          assert.deepEqual(await result.deliveryAttempt(attemptId), observed);
          assert.deepEqual(fixture.counts, {admissions: 1, readers: 1, computes: 1, definitions: 1});
          assert.equal((await attempts(directory)).length, 1);
          assert.equal((await run.status()).status, 'succeeded');
          if (completion === 'fail' && entrance === 'local') {
            pendingRecordState = observed.record.state;
            const originalAttempt = observed.attempt;
            const beforeRetry = {...fixture.counts};
            const admitted = await attempts(directory);
            // The Local response retains the exact delivery-record retry owner.
            // A sealed Client cannot release it while the write remains blocked.
            await assert.rejects(host.close(), error => {
              assert.equal(error.code, 'ClientCleanupPending');
              assert.equal(error.cleanupPending, true);
              assert.equal(error.cleanupHandle, undefined);
              return true;
            });
            assert.equal(reader.state(), 'prefix');
            assert.deepEqual(fixture.counts, beforeRetry);
            assert.deepEqual(await attempts(directory), admitted);
            recordUnavailable = false;
            await host.close();
            // Retry persisted the retained terminal record. It did not reopen
            // a payload, consume another grant or retroactively finish reader.
            assert.equal(reader.state(), 'prefix');
            assert.deepEqual(fixture.counts, beforeRetry);
            assert.deepEqual(await attempts(directory), admitted);
            const observer = await connectOpeningHost(fixture, entrance, directory);
            try {
              const restoredRun = await observer.client.attach(ref);
              observed = await restoredRun.result('answer').deliveryAttempt(attemptId);
              assert.deepEqual(observed.attempt, originalAttempt);
              assert.equal(observed.record.state, 'succeeded');
              assert.notEqual(observed.hostReleaseReceipt, null);
              assert.deepEqual(fixture.counts, beforeRetry);
              closeRetryConfirmed = true;
            } finally {await observer.close();}
          }
        } finally {
          release(); recordUnavailable = false;
          await host.close(); await fixture.close();
        }
        const output = join(directory, 'restart.json');
        execFileSync(process.execPath, [fileURLToPath(new URL('./client-read-opening-restart.fixture.mjs', import.meta.url)),
          JSON.stringify({directory, entrance, ref, attemptId, output})], {timeout: 15000, stdio: 'pipe'});
        const restored = JSON.parse(await readFile(output, 'utf8'));
        assert.deepEqual(restored.ref, ref);
        assert.equal(restored.status, 'succeeded');
        assert.deepEqual(restored.first, observed);
        assert.deepEqual(restored.second, observed);
        assert.deepEqual(restored.counts, {admissions: 0, readers: 0, computes: 0, definitions: 0});
        assert.equal((await attempts(directory)).length, 1);
        console.log('READ_COMPLETION_EVIDENCE', JSON.stringify({entrance, completion, ref, attemptId,
          recordState: observed.record.state, receiptCid: observed.hostReleaseReceipt?.result_delivery_receipt_cid,
          pendingRecordState, closeRetryConfirmed, restartCounts: restored.counts}));
        scratch.passed();
      });
  }
}
