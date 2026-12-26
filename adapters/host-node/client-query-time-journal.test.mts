import assert from 'node:assert/strict';
import test from 'node:test';
import {assertRetainedValuesPolicy} from './fixtures/retained-values-policy.mjs';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

test('installed Journal retains the original invocation time across reopen', async () => {
  const scratch = await createInstalledReadScratch('actql-query-time-journal-', 'installed query-time recovery');
  const first = await observeInstalledRead(scratch.path, {entrance: 'local', retainedQueryTime: true}, 'first.json');
  const reopened = await observeInstalledRead(scratch.path,
    {entrance: 'local', retainedQueryTime: true, ref: first.ref}, 'reopened.json');
  assert.equal(first.state.status, 'succeeded');
  assert.equal(reopened.state.status, 'succeeded');
  assert.deepEqual(reopened.ref, first.ref);
  assert.equal(reopened.definition, first.definition);
  await assertRetainedValuesPolicy(scratch.path, first, reopened);
  const createdAt = Date.parse(JSON.parse(first.definition).created_at);
  assert(createdAt >= first.before && createdAt <= first.after);
  assert.equal(first.rows.length, 1);
  assert.equal(Date.parse(first.rows[0].observed_at), createdAt);
  assert.deepEqual(reopened.rows, first.rows);
  assert.equal(first.counts.physicalStarts, 1);
  assert.equal(reopened.counts.physicalStarts, 0);
  scratch.passed();
});
