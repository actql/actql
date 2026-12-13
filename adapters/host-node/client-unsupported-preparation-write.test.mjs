import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

// These names are unexposed writes. Complete valid submission data must
// never make either name an admission route.
const operations = ['supplement-submission', 'respond-submission-checkpoint'];
for (const entrance of ['local', 'https']) {
  for (const operation of operations) {
    test(`${entrance}: unexposed ${operation} cannot admit a submission or Compute`, async () => {
      const scratch = await createInstalledReadScratch('actql-unsupported-preparation-write-', `${entrance} ${operation}`);
      const saved = await observeInstalledRead(scratch.path, {entrance, unsupportedWrite: operation}, 'unsupported-write.json');
      assert.deepEqual({...saved.untouched, runs: saved.runs, intents: saved.intents},
        {admissions: 0, readers: 0, physicalStarts: 0, interruptions: 0, runs: 0, intents: 0},
        '[check-mutation:unsupported-preparation-no-write]');
      assert.equal(saved.problem, entrance === 'local' ? 'InvalidClientRequest' : 'UnknownClientOperation');
      assert.equal(saved.noOutcome, true);
      assert.equal(saved.terminal.status, 'succeeded');
      assert.deepEqual(saved.rows, [{id: 1}, {id: 2}]);
      assert.deepEqual(saved.counts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0});
      assert.equal(saved.definitions, 1);
      scratch.passed();
    });
  }
}
