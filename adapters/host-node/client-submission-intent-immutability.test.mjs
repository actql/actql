import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

for (const entrance of ['local', 'https']) {
  for (const phase of ['ready', 'not_accepted']) {
    test(`${entrance}: changed Program cannot rebind a ${phase} submission identity`, async () => {
      const scratch = await createInstalledReadScratch('actql-submission-intent-immutable-', `${entrance} ${phase}`);
      const saved = await observeInstalledRead(scratch.path, {entrance, intentConflictPhase: phase}, 'changed-intent-observation.json');
      const {before, after, originalState} = saved;
      assert.equal(saved.originalOutcome.kind, phase);
      assert.deepEqual(saved.originalInput.input, saved.original);
      assert.equal(before.intents.length, 1);
      const durableIntent = JSON.parse(before.intents[0].body);
      const durablePhase = phase === 'ready' ? 'ready' : 'preparation_failed';
      assert.equal(durableIntent.phase, durablePhase);
      const expectedComputes = phase === 'ready' ? 1 : 0;
      assert.equal(before.runs.length, expectedComputes);
      if (phase === 'ready') {
        assert.equal(originalState.status, 'succeeded');
        assert.ok(Number.isSafeInteger(originalState.revision) && originalState.revision >= 0);
        assert.deepEqual(saved.rows, [{id: 1}, {id: 2}]);
        const {run_state_original, run_state_revision, run_state_key} = durableIntent;
        assert.equal(run_state_revision, originalState.revision);
        assert.equal(typeof run_state_key, 'string');
        assert.notEqual(run_state_key, '');
        const {state} = JSON.parse(run_state_original);
        assert.equal(JSON.parse(state).revision, originalState.revision);
      } else assert.equal(originalState, undefined);
      assert.deepEqual({returnedRun: saved.returnedRun,
        intentsUnchanged: JSON.stringify(after.intents) === JSON.stringify(before.intents),
        requestsUnchanged: JSON.stringify(after.runs) === JSON.stringify(before.runs),
        computes: saved.counts.physicalStarts, definitions: saved.definitions},
      {returnedRun: false, intentsUnchanged: true, requestsUnchanged: true,
        computes: expectedComputes, definitions: expectedComputes},
      '[check-mutation:submission-intent-immutable]');
      assert.equal(saved.failureCode, 'SubmissionConflict');
      assert.equal(saved.failureAttempt.kind, 'conflict');
      assert.equal(saved.failureAttempt.reason, 'intent');
      assert.deepEqual(saved.failureInput.input, saved.changed);
      assert.deepEqual(saved.failureInput.submissionRef, saved.submissionRef);
      assert.equal(saved.noFailureOutcome, true);
      assert.equal(saved.observation.observation, 'conflict');
      assert.equal(saved.observation.reason, 'intent');
      assert.deepEqual(saved.originalInputAfter, saved.originalInput);
      assert.deepEqual(saved.restored, saved.originalOutcome);
      assert.deepEqual(saved.afterLookup, before);
      scratch.passed();
    });
  }
}
