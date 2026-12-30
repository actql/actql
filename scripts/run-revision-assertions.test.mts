import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {spawnSync} from 'node:child_process';
import {assertObservedTransition, hasSettledResult, observeSettledResult,
  observedRevision, publishedFacts, withoutObservationClock} from './fixtures/run-revision-assertions.mjs';

const state = () => ({version: 'actql-run-state/0.1', run_id: 'original-run', revision: 1,
  status: 'succeeded', updated_at: '2026-10-17T00:00:00Z',
  control: {revision: 2, cancellation_requested: false, physical_stop: 'unknown'},
  result_available: true, next_action: {kind: 'read_result', results: ['answer']},
  result_availability: {answer: {state: 'available', reason: 'confirmed_present',
    observed_at: '2026-10-17T00:00:00Z'}}});

test('only specified read clocks are ignored without mutating observations', () => {
  const before = state(), after = structuredClone(before);
  after.updated_at = '2026-10-17T00:00:01Z';
  after.result_availability.answer.observed_at = after.updated_at;
  assertObservedTransition(before, after, 'read clocks');
  assert.equal(before.result_availability.answer.observed_at, '2026-10-17T00:00:00Z');
  assert.equal(after.revision, 1);
  assert.deepEqual(publishedFacts(before), publishedFacts(after));
});

test('process observations keep all facts and unselected Result clocks', () => {
  const before = state();
  const after = structuredClone(before);
  after.updated_at = '2026-10-17T00:00:01Z';
  after.result_availability.answer.observed_at = after.updated_at;
  const first = Date.parse(before.updated_at), second = Date.parse(after.updated_at);
  const timed = (value: typeof before, instant: number) =>
    withoutObservationClock(value, instant - 1, instant + 1, ['answer']);
  assert.deepEqual(timed(after, second).facts, timed(before, first).facts);
  assert.equal(timed(after, second).timestamp, second);
  assert.throws(() => timed(after, first), /observation occurred in this process/u);
  assert.throws(() => timed({...after, result_availability: before.result_availability}, second), /Expected values/u);
  assert.throws(() => withoutObservationClock(after, second, second, ['absent']), /Missing Result observation/u);
  assert.notDeepEqual(timed({...after, revision: after.revision + 1}, second).facts, timed(before, first).facts);
  assert.notDeepEqual(withoutObservationClock(after, second, second, []).facts,
    withoutObservationClock(before, first, first, []).facts);
});

test('an unjustified revision increment fails even for a terminal Run', () => {
  const before = state(), after = {...before, revision: 2};
  assert.throws(() => assertObservedTransition(before, after, 'no-op'), /no-op read/u);
});

test('same succeeded status with actual control change requires advancement', () => {
  const before = state(), after = structuredClone(before);
  after.control = {...after.control, revision: 3, physical_stop: 'confirmed'};
  assert.throws(() => assertObservedTransition(before, after, 'control'), /must advance/u);
  after.revision = 2;
  assertObservedTransition(before, after, 'control');
});

test('availability cause, next action and complete control remain facts', () => {
  for (const change of [(value: ReturnType<typeof state>) => {value.result_availability.answer.reason = 'expired';},
    (value: ReturnType<typeof state>) => {value.next_action.results = [];},
    (value: ReturnType<typeof state>) => {value.control.revision++;},
    (value: ReturnType<typeof state>) => {value.control.cancellation_requested = true;}]) {
    const before = state(), after = structuredClone(before);
    change(after);
    assert.throws(() => assertObservedTransition(before, after, 'changed fact'), /must advance/u);
  }
});

test('foreign Run, missing revision, negative revision and rollback fail', () => {
  const before = state();
  assert.throws(() => assertObservedTransition(before, {...before, run_id: 'foreign'}, 'foreign'), /same original/u);
  for (const revision of [undefined, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
    assert.throws(() => observedRevision({...before, revision}, 'invalid'));
  }
  const after = {...before, revision: 0, status: 'failed'};
  assert.throws(() => assertObservedTransition(before, after, 'rollback'), /must advance/u);
});

test('terminal status or repeated counter alone is not settled control', async () => {
  const initial = state(), unchanged = structuredClone(initial), settled = state();
  settled.control = {...settled.control, revision: 3, physical_stop: 'confirmed'};
  settled.revision = 2;
  assert.equal(hasSettledResult(initial, 'answer'), false);
  let reads = 0;
  const run = {async status() {return [unchanged, settled][reads++];}};
  assert.equal(await observeSettledResult(run, initial, 'answer', 'settle', AbortSignal.timeout(1000)), settled);
  assert.equal(reads, 2);
});

test('settled control without an available Result is not the wait baseline', () => {
  const observed = state();
  observed.control.physical_stop = 'confirmed';
  observed.result_availability.answer.state = 'unavailable';
  assert.equal(hasSettledResult(observed, 'answer'), false);
  observed.result_availability.answer.state = 'available';
  assert.equal(hasSettledResult(observed, 'answer'), true);
});

test('churning counters without new facts fail rather than eventually stabilize', async () => {
  const initial = state();
  await assert.rejects(observeSettledResult({async status() {return {...initial, revision: 2};}},
    initial, 'answer', 'churn', AbortSignal.timeout(1000)), /no-op read/u);
});

test('an aborted settle observation never substitutes a settled default', async () => {
  const abort = new AbortController();
  abort.abort(new Error('TestStop'));
  await assert.rejects(observeSettledResult({status() {assert.fail('No read after abort');}},
    state(), 'answer', 'cancel', abort.signal), /TestStop/u);
});

test('both external consumer preparations await shared short-query staging', async () => {
  for (const path of ['test-package-release-install.mjs', 'test-packed-local-standard.mjs']) {
    const source = await readFile(new URL(path, import.meta.url), 'utf8');
    assert.match(source, /\bawait\s+stageShortQueryFixtures\s*\(/u);
  }
});

test('revision zero is a legal earlier observation, not an invented predecessor', () => {
  const before = {...state(), revision: 0}, after = state();
  after.control = {...after.control, revision: 3, physical_stop: 'confirmed'};
  assert.equal(observedRevision(before, 'zero'), 0);
  assertObservedTransition(before, after, 'real transition');
  assert.equal(after.revision > before.revision, true);
});

function observationEvidence(error: Error) {
  const line = error.message.split('\n').find(value => value.startsWith('RUN_STATE_OBSERVATIONS '));
  assert.notEqual(line, undefined);
  return JSON.parse(line!.slice('RUN_STATE_OBSERVATIONS '.length)) as Record<string, unknown>;
}

test('failed revision assertion retains both complete public responses and compared facts', () => {
  const before = state(), after = structuredClone(before);
  after.revision = 3;
  after.updated_at = '2026-10-17T00:00:02Z';
  after.result_availability.answer.observed_at = after.updated_at;
  const originals = structuredClone({before, after});
  assert.throws(() => assertObservedTransition(before, after, 'https after wait'), (error: assert.AssertionError) => {
    assert.equal(error.code, 'ERR_ASSERTION');
    assert.equal(error.actual, 3);
    assert.equal(error.expected, 1);
    assert.equal(error.operator, 'strictEqual');
    const pair = observationEvidence(error);
    assert.deepEqual(pair, {label: 'https after wait', ...originals,
      beforeFacts: publishedFacts(before), afterFacts: publishedFacts(after)});
    assert.match(error.stack!, /assertObservedTransition/u);
    assert.match(error.stack!, /RUN_STATE_OBSERVATIONS/u);
    return true;
  });
  assert.deepEqual({before, after}, originals);
});

test('changed facts and a foreign Run remain refusals with their original public pair', () => {
  for (const [label, change, reason] of [
    ['control', (value: ReturnType<typeof state>) => {value.control.physical_stop = 'confirmed';}, /must advance/u],
    ['foreign', (value: ReturnType<typeof state>) => {value.run_id = 'foreign';}, /same original/u],
  ] as const) {
    const before = state(), after = structuredClone(before);
    change(after);
    assert.throws(() => assertObservedTransition(before, after, label), (error: assert.AssertionError) => {
      assert.match(error.message, reason);
      const pair = observationEvidence(error);
      assert.deepEqual(pair.before, before);
      assert.deepEqual(pair.after, after);
      return true;
    });
  }
});

test('oversized observation evidence stays bounded and never substitutes a partial pair', () => {
  const before = {...state(), fixtureData: 'x'.repeat(80 * 1024)};
  assert.throws(() => assertObservedTransition(before, {...before, revision: 2}, 'large'), (error: assert.AssertionError) => {
    assert.equal(error.actual, 2);
    assert.equal(error.expected, 1);
    const record = observationEvidence(error);
    assert.equal(record.available, false);
    assert.equal(record.reason, 'observation_pair_byte_limit');
    assert((record.bytes as number) > 64 * 1024);
    assert.equal(Object.hasOwn(record, 'before'), false);
    assert(Buffer.byteLength(error.message) < 1024);
    return true;
  });
});

test('uncaught child assertion exposes the exact public pair through the ordinary stderr path', () => {
  const before = state(), after = {...before, revision: 2};
  const fixture = new URL('./fixtures/run-revision-assertions.mjs', import.meta.url).href;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e',
    `import {assertObservedTransition} from ${JSON.stringify(fixture)};
     assertObservedTransition(${JSON.stringify(before)}, ${JSON.stringify(after)}, 'child');`],
  {encoding: 'utf8', timeout: 10_000, maxBuffer: 128 * 1024});
  assert.equal(result.error, undefined);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /AssertionError \[ERR_ASSERTION\]/u);
  const line = result.stderr.split('\n').find(value => value.startsWith('RUN_STATE_OBSERVATIONS '));
  assert.notEqual(line, undefined);
  const pair = JSON.parse(line!.slice('RUN_STATE_OBSERVATIONS '.length));
  assert.deepEqual(pair.before, before);
  assert.deepEqual(pair.after, after);
});
