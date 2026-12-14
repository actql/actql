import assert from 'node:assert/strict';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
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

test('HTTPS cold delivery reuses the same attempt and refuses a different format before reading',
  {timeout: 20000}, async () => {
    const scratch = await createInstalledReadScratch('actql-delivery-format-', 'HTTPS cold delivery binding');
    const original = await observeInstalledRead(scratch.path,
      {entrance: 'https', completion: 'commit'}, 'original.json');
    assert.deepEqual(original.counters, {lost: 0, readers: 1, physicalStarts: 1});
    assert.equal(original.observed.record.state, 'succeeded');
    assert.equal(original.admissions.rows.length, 1);
    assert.equal(original.admissions.rows[0].usage.use_count, 1);
    const reopened = await observeInstalledRead(scratch.path, {
      entrance: 'https', ref: original.ref, attemptId: original.attemptId, replayFormats: true,
    }, 'restart.json');
    assert.deepEqual(reopened.ref, original.ref);
    assert.deepEqual(reopened.replays, [
      {format: 'jsonl', status: 200, body: ''},
      {format: 'csv', status: 500, body: {code: 'ClientHostFailure'}},
    ]);
    assert.deepEqual(reopened.first, original.observed);
    assert.deepEqual(reopened.second, original.observed);
    assert.deepEqual(reopened.admissions, original.admissions);
    assert.deepEqual(reopened.counters, {lost: 0, readers: 0, physicalStarts: 0});
    scratch.passed();
    scratch.close();
  });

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

for (const entrance of ['local', 'https']) {
  for (const part of ['record', 'receipt', 'initial record', 'unrelated record']) {
    test(`${entrance}: a foreign saved delivery ${part} does not affect a sibling attempt`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-delivery-originals-', `${entrance} foreign ${part}`);
        const initial = part === 'initial record';
        const retainStreaming = part === 'unrelated record';
        const faultAtOpening = initial || retainStreaming;
        const seeded = await observeInstalledRead(scratch.path,
          faultAtOpening ? {entrance, phase: 'after-commit'} : {entrance, terminator: 'rows'}, 'original.json');
        const {ref, admissions} = seeded;
        const deliveries = faultAtOpening ? [seeded.observed, seeded.baseline] : [seeded.original, seeded.freshAttempt];
        const [original, sibling] = retainStreaming ? deliveries.toReversed() : deliveries;
        assert.equal(original.record.state, initial ? 'streaming' : 'succeeded');
        if (faultAtOpening) assert.deepEqual(seeded.counters, {lost: 1, readers: 1, physicalStarts: 1});
        assert.equal(sibling.record.state, retainStreaming ? 'streaming' : 'succeeded');
        assert.equal(admissions.rows.length, 2);
        assert.notEqual(original.attempt.attempt_id, sibling.attempt.attempt_id);
        assert.equal(original.attempt.run_definition_cid, sibling.attempt.run_definition_cid);
        const namespace = part === 'record' || retainStreaming ? 'delivery_record_head' : 'publication_contract';
        const key = attempt => {
          if (namespace === 'delivery_record_head') return attempt.attempt.delivery_attempt_cid;
          if (part === 'receipt') return attempt.hostReleaseReceipt.result_delivery_receipt_cid;
          return attempt.record.delivery_record_cid;
        };
        const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
        const path = join(scratch.path, 'host', stateDirectory, journalDatabaseFile);
        const select = database => database.prepare(
          'SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
        const database = new DatabaseSync(path, {allowExtension: false});
        let edited, initialHead;
        try {
          const saved = select(database).get(namespace, key(original));
          const foreign = select(database).get(namespace, key(sibling));
          assert.ok(saved && foreign);
          assert.notDeepEqual(saved.body, foreign.body);
          if (initial) {
            initialHead = select(database).get('delivery_record_head', original.attempt.delivery_attempt_cid);
            assert.equal(initialHead?.revision, 0);
            assert.deepEqual(initialHead?.body, saved.body);
          }
          const update = database.prepare(
            'UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ? AND body = ?');
          assert.equal(update.run(foreign.body, namespace, key(original), saved.body).changes, 1);
          edited = {revision: saved.revision, body: foreign.body};
        } finally {database.close();}

        const reopened = await observeInstalledRead(scratch.path, {entrance, ref,
          attemptId: sibling.attempt.attempt_id, damagedAttemptId: original.attempt.attempt_id}, 'restart.json');
        assert.deepEqual(reopened.ref, ref);
        assert.equal(reopened.status, 'succeeded');
        assert.equal(reopened.refused, 'ClientHostFailure');
        assert.deepEqual(reopened.first, sibling);
        assert.deepEqual(reopened.second, sibling);
        assert.deepEqual(reopened.admissions, admissions);
        assert.deepEqual(reopened.counters, {lost: 0, readers: 0, physicalStarts: 0});
        const readback = new DatabaseSync(path, {readOnly: true, allowExtension: false});
        try {
          const saved = select(readback).get(namespace, key(original));
          assert.equal(saved?.revision, edited.revision);
          assert.deepEqual(saved?.body, edited.body);
          if (initial) assert.deepEqual(
            select(readback).get('delivery_record_head', original.attempt.delivery_attempt_cid), initialHead);
        } finally {readback.close();}
        scratch.passed();
        scratch.close();
      });
  }
}
