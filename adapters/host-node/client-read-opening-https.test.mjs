import assert from 'node:assert/strict';
import test from 'node:test';
import {readOpeningCases} from './client-read-opening-cases.fixture.mjs';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

for (const {name, run} of readOpeningCases('https')) {
  test(name, {timeout: 20000}, run);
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
