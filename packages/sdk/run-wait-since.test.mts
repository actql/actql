import type {TestContext} from 'node:test';

import assert from 'node:assert/strict';
import test from 'node:test';
import {connectInProcess} from './internal/client.mjs';
import {validClientBody} from '@actql/client-wire';

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const ref = {namespaceId:'wait-original', authorityScopeCid:cid('a'), runDefinitionCid:cid('b')};
const profile = {version:'actql-client-host/0.1', mode:'local', owner:'local', durability:'durable',
  scopeRef:'wait-principal', capabilities:[], limits:{maxReadWireBytes:4096, maxRowWireBytes:1024,
    maxRowRetainedValueBytes:1024, maxRetainedValueBytes:4096, maxRows:10, maxBatchRows:3,
    maxBatchRetainedValueBytes:1024}};
const state = (revision: number, status = 'succeeded') => ({version:'actql-run-state/0.1',
  run_id:'original-wait-run', revision, status, updated_at:'2026-10-16T00:00:00.000Z',
  next_action:{kind:'none'}, result_available:false, result_availability:{},
  control:{revision:99, cancellation_requested:false, physical_stop:'unknown'}});

async function fixture(t: TestContext, answer: (operation: string, body: Record<string, unknown>) => unknown) {
  const calls: {operation: string; body: Record<string, unknown>}[] = [];
  const client = await connectInProcess({mode:'local', owner:'local'}, {perform(operation: string, body: Record<string, unknown>) {
    calls.push({operation, body});
    if (operation === 'connect') return profile;
    if (operation === 'attach') return {ref, durability:'durable', revision:1};
    if (operation === 'close') return;
    return answer(operation, body);
  }});
  t.after(() => client.close());
  return {run:await client.attach(ref), calls};
}

test('wait wire requires an explicit nullable safe state revision, not control revision', async t => {
  const {run, calls} = await fixture(t, () => state(7));
  assert.equal((await run.wait({since:6})).revision, 7);
  assert.equal((await run.wait()).revision, 7);
  assert.deepEqual(calls.filter(call => call.operation === 'wait').map(call => call.body.since), [6,null]);
  const body = calls.find(call => call.operation === 'wait')!.body;
  assert.equal(validClientBody('wait', body), true);
  const {since, ...missing} = body;
  assert.equal(validClientBody('wait', missing), false);
  for (const bad of [-1, 1.5, 9007199254740992, '6', true, NaN, Infinity]) {
    assert.equal(validClientBody('wait', {...body, since:bad}), false);
    await assert.rejects(run.wait({since:bad as number}), {code:'InvalidWaitRevision'});
  }
  assert.equal(calls.filter(call => call.operation === 'wait').length, 2);
});

test('wait rejects equal older or unstable replies and missing state revision', async t => {
  let response = state(7);
  const {run} = await fixture(t, () => response);
  for (const reply of [state(6), state(5), state(7,'running'), (() => {
    const result = state(7); delete (result as Partial<typeof result>).revision; return result;
  })()]) {
    response = reply;
    await assert.rejects(run.wait({since:6}), {code:'InvalidHostRunState'});
  }
  response = state(7);
  assert.equal((await run.wait({since:6})).revision, 7);
});

test('attached observations reject a different Run and delayed older state despite newer control', async t => {
  let response = state(7);
  const {run} = await fixture(t, () => response);
  await run.status();
  response = {...state(8), run_id:'foreign-run'};
  await assert.rejects(run.status(), {code:'InvalidHostRunState'});
  response = {...state(6), control:{...state(6).control, revision:100}};
  await assert.rejects(run.status(), {code:'InvalidHostRunState'});
  response = state(8);
  assert.equal((await run.wait({since:7})).revision, 8);
});

test('wait timeout and cancellation do not dispatch a Run control operation', async t => {
  const {run, calls} = await fixture(t, () => state(7));
  const timeout = new AbortController();
  timeout.abort(new DOMException('deadline', 'TimeoutError'));
  await assert.rejects(run.wait({since:7, signal:timeout.signal}), {code:'WaitTimeout'});
  const abort = new AbortController(); abort.abort();
  await assert.rejects(run.wait({since:7, signal:abort.signal}), {code:'WaitAborted'});
  assert.deepEqual(calls.map(call => call.operation), ['connect','attach']);
});

test('SDK wait correlation preserves checkpoint and Unknown waiting observations', async t => {
  const checkpoint = {...state(8, 'waiting_checkpoint'), checkpoint:{checkpoint_id:'checkpoint',
    checkpoint_cid:cid('c'), kind:'run_scope'},
  next_action:{kind:'resolve_checkpoint', checkpoint_id:'checkpoint'}};
  const unknown = {...state(8, 'needs_reconciliation'),
    next_action:{kind:'reconcile_run', reason:'execution_unknown'}};
  for (const original of [checkpoint, unknown, state(8,'failed'), state(8,'cancelled')]) {
    const {run} = await fixture(t, () => original);
    assert.equal((await run.wait({since: 7})).status, original.status);
    await assert.rejects(run.wait({since: 8}), {code: 'InvalidHostRunState'});
    assert.equal((await run.wait()).status, original.status);
  }
});

async function expectRunObservation(t: TestContext, value: unknown, accepted: boolean) {
  const {run} = await fixture(t, () => value);
  if (accepted) assert.deepEqual(await run.status(), value);
  else await assert.rejects(run.status());
}

test('Run reconciliation is distinct from the unchanged Effect action', async t => {
  const state = {version: 'actql-run-state/0.1', run_id: 'run-a', revision: 4,
    status: 'needs_reconciliation', updated_at: '2026-09-27T00:00:00.000Z',
    result_available: false, result_availability: {answer: {
      state: 'unavailable', reason: 'not_published',
      observed_at: '2026-09-27T00:00:00.000Z'}},
    next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}};
  await expectRunObservation(t, state, true);
  await expectRunObservation(t, {...state,
    next_action: {kind: 'reconcile', effects: ['write']}}, true);
  for (const action of [
    {kind: 'reconcile', effects: []},
    {kind: 'reconcile_run'},
    {kind: 'reconcile_run', reason: 'execution_unknown', effects: []},
    {kind: 'reconcile_run', reason: 'failed'},
  ]) await expectRunObservation(t, {...state, next_action: action}, false);
  for (const status of ['succeeded', 'failed', 'cancelled', 'running']) {
    await expectRunObservation(t, {...state, status}, false);
  }
});

test('Effect-only Run state wire keeps approval and reconciliation without public Results', async t => {
  const state = {version: 'actql-run-state/0.1', run_id: 'run-effect', revision: 9,
    status: 'succeeded', updated_at: '2026-09-24T00:30:00.000Z',
    next_action: {kind: 'none'}, result_available: false, result_availability: {}};
  await expectRunObservation(t, state, true);
  await expectRunObservation(t, {...state, result_available: true}, false);
  await expectRunObservation(t, {...state, next_action: {kind: 'read_result', results: ['hidden']}}, false);
  const checkpoint = {checkpoint_id: 'paused', checkpoint_cid: `sha256:${'c'.repeat(64)}`,
    kind: 'effect_set'};
  const waiting = {...state, status: 'waiting_checkpoint', checkpoint,
    next_action: {kind: 'resolve_checkpoint', checkpoint_id: 'paused'}};
  await expectRunObservation(t, waiting, true);
  await expectRunObservation(t, {...waiting, next_action: {kind: 'none'}}, false);
  await expectRunObservation(t, {...state, status: 'needs_reconciliation',
    next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}}, true);
  await expectRunObservation(t, {...state, status: 'needs_reconciliation'}, false);
});

test('SDK observations check nested availability and action wire',
  async t => {
    const at = '2026-09-24T00:30:00.000Z';
    const state = {version: 'actql-run-state/0.1', run_id: 'run-a', revision: 12,
      status: 'succeeded', updated_at: at,
      next_action: {kind: 'read_result', results: ['answer']},
      result_available: true,
      result_availability: {answer: {state: 'available',
        reason: 'confirmed_present', observed_at: at}}};
    await expectRunObservation(t, state, true);
    await expectRunObservation(t, {...state, revision: 0}, true);
    await expectRunObservation(t, {...state, revision: Number.MAX_SAFE_INTEGER}, true);
    const missingRevision = {...state};
    delete (missingRevision as Partial<typeof missingRevision>).revision;
    for (const changed of [
      missingRevision,
      {...state, status: 'other'},
      {...state, result_available: 'true'},
      {...state, next_action: {kind: 'read_result', results: []}},
      {...state, next_action: {kind: 'none', results: ['answer']}},
      {...state, result_availability: {}},
      {...state, result_availability: {answer: {...state.result_availability.answer,
        reason: 'store_query_failed'}}},
      {...state, checkpoint: {checkpoint_id: 'paused',
        checkpoint_cid: `sha256:${'c'.repeat(64)}`, kind: 'run_scope'}},
      {...state, result_availability: {'': state.result_availability.answer}},
      ...[undefined, null, -1, 1.5, Number.MAX_SAFE_INTEGER + 1, '12'].map(revision => ({...state, revision})),
    ]) await expectRunObservation(t, changed, false);
  });
