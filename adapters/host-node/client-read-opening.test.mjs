import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

for (const entrance of ['local', 'https']) {
  for (const phase of ['before-commit', 'after-commit']) {
    test(`${entrance}: opening reply lost ${phase} is looked up without reopening or consuming another grant`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-read-opening-', `${entrance} ${phase}`);
        const directory = scratch.path;
        const original = await observeInstalledRead(directory, {entrance, phase}, 'original.json');
        const expectedAttempts = phase === 'after-commit' ? 2 : 1;
        assert.equal(original.admissions.rows.length, expectedAttempts, '[check-mutation:read-opening-no-retry]');
        assert.deepEqual(original.counters, {lost: 1, readers: 1, physicalStarts: 1}, '[check-mutation:read-opening-no-retry]');
        const restored = await observeInstalledRead(directory, {entrance, phase,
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
        scratch.close();
      });
  }
}

// The same actual published Program and physical Store exercise receipt
// durability. These two-row cases do not establish the later 121-row Run.
for (const entrance of ['local', 'https']) {
  test(`${entrance}: a lost failed-delivery COMMIT reply preserves the failure after restart`,
    {timeout: 20000}, async () => {
      const scratch = await createInstalledReadScratch('actql-read-failure-commit-', `${entrance} failed delivery`);
      const directory = scratch.path;
      const original = await observeInstalledRead(directory, {entrance, failedReadCommitLoss: true}, 'original.json');
      assert.deepEqual(original.counters, {lost: 1, readers: 1, physicalStarts: 1});
      const restored = await observeInstalledRead(directory,
        {entrance, ref: original.ref, attemptId: original.attemptId}, 'restart.json');
      assert.deepEqual(restored.ref, original.ref);
      assert.equal(restored.status, 'succeeded');
      assert.deepEqual(restored.first, original.observed);
      assert.deepEqual(restored.second, original.observed);
      assert.deepEqual(restored.admissions, original.admissions);
      assert.deepEqual(restored.counters, {lost: 0, readers: 0, physicalStarts: 0});
      scratch.passed();
      scratch.close();
    });
}

for (const entrance of ['local', 'https']) {
  for (const completion of ['commit', 'fail', 'lost-reply']) {
    test(`${entrance}: published Run read waits for durable receipt record (${completion})`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-read-completion-', `${entrance} ${completion}`);
        const directory = scratch.path;
        const original = await observeInstalledRead(directory, {entrance, completion}, 'original.json');
        assert.deepEqual(original.counters, {lost: completion === 'lost-reply' ? 1 : 0,
          readers: 1, physicalStarts: 1});
        const restored = await observeInstalledRead(directory,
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
        scratch.close();
      });
  }
}
