import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expected = (operation, ref) => ({kind: 'unavailable', problem: 'observation_unavailable', operation,
  next: {operation: 'status', ref},
  summary: 'The Run observation could not be completed. Its execution, Effect, publication and release outcomes are not established by this failure.',
  hint: 'Refresh the original Run under current authorization. This observation establishes no execution, Effect, publication or release outcome and grants no write retry.'});
for (const entrance of ['local', 'https']) {
  test(`${entrance}: unavailable Run observations preserve publication and original lookup`, {timeout: 20000}, async () => {
    const scratch = await createInstalledReadScratch('actql-run-observation-unavailable-', `${entrance} original Run observation`);
    const saved = await observeInstalledRead(scratch.path, {entrance, runObservation: true}, 'unavailable.json');
    assert.equal(saved.terminal.status, 'succeeded');
    assert.equal(saved.terminal.result_available, true);
    assert.equal(saved.observations.length, 4);
    for (const {operation, loss, captured, sent, formatted, counts, afterRecovery} of saved.observations) {
      const view = expected(operation, saved.ref);
      assert.equal(captured.clientError, true);
      assert.deepEqual(captured.view, view, '[check-mutation:run-unavailable-public]');
      assert.equal(captured.code, loss ? 'ClientTransportUnknown' : 'ClientConnectionDenied');
      assert.doesNotMatch(captured.description, /InjectedRunObservationLoss|fixture-token/,
        '[check-mutation:run-unavailable-public-disclosure]');
      for (const {format, value} of captured.presentation) {
        if (format === 'json') assert.deepEqual(JSON.parse(value), {
          domain: 'observation', explanation: view,
          presentation: {locale: 'en', translationRevision: '2026-10-09.operations.en.13'},
        }, '[check-mutation:run-format-public]');
        else {
          assert.ok(value.includes('observation/unavailable:'));
          assert.ok(value.includes(saved.ref.runDefinitionCid));
        }
      }
      const localized = JSON.parse(captured.localized).explanation;
      assert.deepEqual({kind: localized.kind, problem: localized.problem, operation: localized.operation, next: localized.next},
        {kind: 'unavailable', problem: 'observation_unavailable', operation, next: {operation: 'status', ref: saved.ref}});
      assert.deepEqual(captured.afterEdit, view);
      assert.equal(captured.withoutCustody, true);
      assert.equal(formatted, sent);
      assert.deepEqual(counts, saved.before, '[check-mutation:run-unavailable-public-passive]');
      assert.deepEqual(afterRecovery, view);
    }
    assert.equal(saved.restored.status, 'succeeded');
    assert.equal(saved.restored.revision, saved.terminal.revision);
    assert.deepEqual(saved.restored.control, saved.terminal.control);
    assert.deepEqual(saved.rows, [{id: 1}, {id: 2}]);
    assert.deepEqual(saved.counts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0});
    assert.equal(saved.definitions, 1);
    scratch.passed();
  });
}
