import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const firstRows = [{id: 1}, {id: 2}];
const freshRows = [{id: 2}, {id: 1}];

for (const entrance of ['local', 'https']) {
  for (const consumer of ['rows', 'all']) {
    test(`${entrance}: explicit reordered ${consumer} reread never skips the previous prefix`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-read-reorder-',
          `${entrance} ${consumer} reordered reread`);
        const observed = await observeInstalledRead(scratch.path, {entrance, terminator: consumer, reorder: true},
          'reordered-read-observation.json');
        assert.equal(observed.isClientFailure, true);
        assert.deepEqual(observed.seen, consumer === 'rows' ? firstRows : []);
        assert.equal(observed.diagnostics.rowsYielded, consumer === 'rows' ? 2 : 0);
        assert.equal(observed.original.record.state, 'succeeded');
        assert.deepEqual(observed.before, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0});
        assert.deepEqual(observed.afterExplanation, observed.before);
        for (const {output} of observed.formats) assert.ok(output);
        assert.deepEqual(observed.freshRows, freshRows, '[check-mutation:read-reordered-whole-value]');
        assert.equal(observed.freshYielded, 2);
        assert.equal(observed.freshState, 'complete');
        const delivered = observed.freshAttempt;
        assert.notEqual(delivered.attempt.attempt_id, observed.attemptId);
        const births = observed.admissions.rows.map(row => row.attempt);
        assert.equal(births.length, 2);
        assert.equal(new Set(births.map(value => value.result_read_grant_cid)).size, 2);
        for (const birth of births) {
          for (const field of ['run_definition_cid', 'result_manifest_cid', 'result_artifact_cid',
            'serialization_contract_cid']) assert.match(birth[field], /^sha256:[0-9a-f]{64}$/u);
          assert.equal(birth.result_name, 'answer');
        }
        assert.equal(new Set(births.map(value => JSON.stringify([
          value.run_definition_cid, value.result_manifest_cid, value.result_name,
          value.result_artifact_cid, value.serialization_contract_cid,
        ]))).size, 1);
        assert.equal(observed.admissions.definitions, 1);
        assert.deepEqual(observed.after, {admissions: 2, readers: 2, physicalStarts: 1, interruptions: 0});
        assert.equal(delivered.record.state, 'succeeded');
        assert.notEqual(delivered.hostReleaseReceipt, null);
        assert.deepEqual(observed.retainedAfterRead, observed.original);
        assert.deepEqual(observed.finalExplanation, observed.diagnostics);
        assert.equal(observed.finalStatus, 'succeeded');
        scratch.passed();
      });
  }
}
