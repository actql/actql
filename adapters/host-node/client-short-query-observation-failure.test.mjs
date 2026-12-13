import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expected = ref => ({kind: 'unavailable', problem: 'observation_unavailable', operation: 'wait',
  next: {operation: 'status', ref},
  summary: 'The Run observation could not be completed. Its execution, Effect, publication and release outcomes are not established by this failure.',
  hint: 'Refresh the original Run under current authorization. This observation establishes no execution, Effect, publication or release outcome and grants no write retry.'});
for (const entrance of ['local', 'https']) {
  for (const language of ['sql', 'aql']) {
    test(`${entrance}/${language}: short query observation failure preserves the original published Run without retry`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-short-query-observation-', `${entrance}/${language} original short query`);
        const saved = await observeInstalledRead(scratch.path, {entrance, queryLanguage: language}, 'short-query.json');
        const {captured, ref, input} = saved;
        const view = expected(ref);
        assert.equal(captured.clientError, true);
        assert.equal(captured.code, 'QueryObservationUnknown');
        assert.equal(captured.causeCode, 'ClientConnectionDenied');
        assert.deepEqual(captured.view, view, '[check-mutation:query-run-public]');
        assert.deepEqual(input?.input, {text: 'SELECT 1 AS id', format: language === 'sql' ? 'sql' : 'aql-text'},
          '[check-mutation:query-input-public]');
        assert.equal(input.requestId, saved.requestId);
        for (const {format, value} of captured.presentation) {
          if (format === 'json') assert.deepEqual(JSON.parse(value).explanation, view);
          else {
            assert.ok(value.includes('observation/unavailable:'));
            assert.ok(value.includes(ref.runDefinitionCid));
          }
        }
        assert.equal(captured.withoutCustody, true);
        assert.doesNotMatch(captured.description, /fixture-token/);
        assert.deepEqual(saved.after, saved.before, '[check-mutation:query-public-passive]');
        assert.deepEqual(saved.beforeRecovery, {admissions: 0, readers: 0, physicalStarts: 1, interruptions: 0});
        assert.equal(saved.terminal.status, 'succeeded');
        assert.equal(saved.terminal.result_available, true);
        assert.deepEqual(saved.rows, [{id: 1}]);
        assert.deepEqual(saved.counts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0});
        assert.equal(saved.definitions, 1);
        assert.deepEqual(saved.afterRecovery, view);
        scratch.passed();
      });
  }
}
