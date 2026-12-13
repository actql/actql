import assert from 'node:assert/strict';
import test from 'node:test';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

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
        const original = await observeInstalledOpening(directory, {entrance, completion}, 'original.json');
        assert.deepEqual(original.counters, {lost: 0, readers: 1, physicalStarts: 1});
        const restored = await observeInstalledOpening(directory,
          {entrance, ref: original.ref, attemptId: original.attemptId}, 'restart.json');
        assert.deepEqual(restored.ref, original.ref);
        assert.equal(restored.status, 'succeeded');
        assert.deepEqual(restored.second, restored.first);
        assert.deepEqual(restored.admissions, original.admissions);
        assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
        if (original.expectCloseRetry) {
          assert.deepEqual(restored.first.attempt, original.observed.attempt);
          assert.equal(restored.first.record.state, 'succeeded');
          assert.notEqual(restored.first.hostReleaseReceipt, null);
        } else {
          assert.deepEqual(restored.first, original.observed);
        }
        console.log('READ_COMPLETION_EVIDENCE', JSON.stringify({entrance, completion,
          ref: original.ref, attemptId: original.attemptId, recordState: restored.first.record.state,
          receiptCid: restored.first.hostReleaseReceipt?.result_delivery_receipt_cid,
          closeRetryConfirmed: original.expectCloseRetry, restartCounts: restored.counters}));
        scratch.passed();
      });
  }
}
