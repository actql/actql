import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import type {RunState} from '../../packages/sdk/index.mjs';
import {withoutObservationClock} from './run-revision-assertions.mjs';

export function savedRunState(journal: string, runId: string): RunState {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const saved = database.prepare(`SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'),
    '$.state') AS wire FROM actql_records WHERE namespace='client_submitted_intents' AND
    json_extract(json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state'), '$.run_id')=?`).all(runId);
    assert.equal(saved.length, 1);
    return JSON.parse(String(saved[0].wire));
  } finally {database.close();}
}

export function assertSourceAvailability(before: RunState, after: RunState, names: readonly string[], verifyAvailability: boolean) {
  const results = names.toSorted();
  function assertAvailability(state: RunState) {
    const {next_action, result_available: available, result_availability, revision, updated_at, ...run} = state;
    assert.deepEqual(next_action, {kind: available ? 'read_result' : 'refresh_availability', results});
    assert.deepEqual(Object.keys(result_availability).sort(), results);
    for (const name of results) {
      assert.deepEqual(result_availability[name], {
        observed_at: updated_at,
        state: available ? 'available' : 'unknown',
        reason: available ? 'confirmed_present' : 'verification_pending',
      });
    }
    return {run, revision, updated_at};
  }
  const previous = assertAvailability(before);
  const current = assertAvailability(after);
  assert.deepEqual(current.run, previous.run, 'Cold reading keeps the same terminal Run and control state');
  if (verifyAvailability || before.result_available) assert.equal(after.result_available, true);
  const refreshed = after.result_available && !before.result_available;
  assert.equal(current.revision, previous.revision + (refreshed ? 1 : 0));
  if (refreshed) {
    assert(Date.parse(current.updated_at) >= Date.parse(previous.updated_at));
  } else {
    assert.equal(current.updated_at, previous.updated_at);
  }
}

export function assertSavedRunReread(journal: string, original: RunState, observed: RunState, names: readonly string[],
  {startedAt, finishedAt}: {startedAt: number; finishedAt: number}) {
  const saved = savedRunState(journal, original.run_id);
  assertSourceAvailability(original, saved, names, true);
  const current = withoutObservationClock(observed, startedAt, finishedAt, names);
  if (!original.result_available) {
    assert.deepEqual(observed, saved, 'The first confirmed availability is the stored Run observation');
    return;
  }
  assert.deepEqual(saved, original, 'A cold reread leaves the stored Run observation intact');
  const savedAt = Date.parse(saved.updated_at);
  assert(current.timestamp >= savedAt, 'The current observation is at least as recent as the saved original');
  const durable = withoutObservationClock(saved, savedAt, savedAt, names);
  assert.deepEqual(current.facts, durable.facts, 'Cold status keeps every published fact of the original Run');
}
