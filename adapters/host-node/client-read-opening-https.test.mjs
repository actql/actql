import assert from 'node:assert/strict';
import test from 'node:test';
import {readOpeningCases} from './client-read-opening-cases.fixture.mjs';
import {createReadScratch, observeAdoptedRead} from './fixtures/installed-read-observation.mjs';
import './client-read-competition.test.mjs';

for (const {name, run} of readOpeningCases('https')) {
  test(name, {timeout: 20000}, run);
}

test('HTTPS cold delivery reuses the same attempt and refuses a different format before reading',
  {timeout: 20000}, async () => {
    const scratch = await createReadScratch('actql-delivery-format-', 'HTTPS cold delivery binding');
    const original = await observeAdoptedRead(scratch.path,
      {entrance: 'https'}, 'original.json');
    assert.deepEqual(original.counters, {lost: 0, readers: 1, physicalStarts: 1});
    const [observed] = original.deliveries;
    assert.equal(observed.record.state, 'succeeded');
    assert.equal(original.admissions.rows.length, 1);
    assert.equal(original.admissions.rows[0].usage.use_count, 1);
    const reopened = await observeAdoptedRead(scratch.path, {
      entrance: 'https', ref: original.ref, attemptId: observed.attempt.attempt_id, replayFormats: true,
    }, 'restart.json');
    assert.deepEqual(reopened.ref, original.ref);
    assert.deepEqual(reopened.replays, [
      {format: 'jsonl', status: 200, body: ''},
      {format: 'csv', status: 500, body: {code: 'ClientHostFailure'}},
    ]);
    assert.deepEqual(reopened.first, observed);
    assert.deepEqual(reopened.second, observed);
    assert.deepEqual(reopened.admissions, original.admissions);
    assert.deepEqual(reopened.counters, {lost: 0, readers: 0, physicalStarts: 0});
    scratch.passed();
    scratch.close();
  });
