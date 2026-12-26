import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {createReadScratch, observeAdoptedRead} from './fixtures/installed-read-observation.mjs';

test('HTTPS competing readers open one stream for the same saved delivery attempt', {timeout: 30000}, async () => {
  const scratch = await createReadScratch('actql-competing-readers-', 'HTTPS competing readers');
  const initial = await observeAdoptedRead(scratch.path, {entrance: 'https', concurrentAttempt: true}, 'first.json');
  const originalBytes = '{"id":1}\n{"id":2}\n';
  const replies: {status: number; body: string}[] = initial.replies;
  assert.deepEqual(replies.map(reply => reply.status), [200, 200]);
  assert.deepEqual(replies.map(reply => reply.body).sort(), ['', originalBytes + '\x1e']);
  assert.deepEqual(initial.counters, {lost: 0, readers: 1, physicalStarts: 1});
  assert.equal(initial.admissions.definitions, 1);
  assert.equal(initial.admissions.rows.length, 1);
  const [admission] = initial.admissions.rows;
  assert.equal(admission.usage.use_count, 1);
  assert.equal(initial.observed.attempt.attempt_id, initial.attemptId);
  assert.equal(initial.observed.attempt.delivery_attempt_cid, admission.attempt.delivery_attempt_cid);
  assert.equal(initial.observed.record.state, 'succeeded');
  const receipt = initial.observed.hostReleaseReceipt;
  assert.equal(receipt.delivered_byte_count, Buffer.byteLength(originalBytes));
  assert.equal(receipt.delivered_sha256, createHash('sha256').update(originalBytes).digest('hex'));
  assert.equal(receipt.result_delivery_receipt_cid, initial.observed.record.result_delivery_receipt_cid);

  const reopened = await observeAdoptedRead(scratch.path,
    {entrance: 'https', publicReceipt: true, ref: initial.ref, attemptId: initial.attemptId}, 'reopened.json');
  assert.notEqual(reopened.pid, initial.pid);
  assert.deepEqual(reopened.ref, initial.ref);
  assert.equal(reopened.status, 'succeeded');
  assert.deepEqual(reopened.first, initial.observed);
  assert.equal(reopened.physicalStarts, 0);
  scratch.passed();
  scratch.close();
});
