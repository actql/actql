import {submissionEpoch, originalSubmission, heldSubmissionAttempt} from './submission-fixture.mjs';
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import type {ClientHostOperation} from '@actql/client-wire';
import type {EmbeddedLocalOptions} from './host-port.mjs';
import type {RuntimeHostPort} from './internal/transport.mjs';
import {readFileSync} from 'node:fs';
import * as sdk from './index.mjs';

const connectSynchronous: (options: EmbeddedLocalOptions, port: RuntimeHostPort) =>
  ReturnType<typeof sdk.connectInProcess> = (options, port) =>
  Reflect.apply(sdk.connectInProcess, undefined, [options, port]);

const cid = (value: string) => `sha256:${value.repeat(64)}`;
const ref = {namespaceId: 'namespace', authorityScopeCid: cid('a'), runDefinitionCid: cid('b')};
const cancelRef = {...ref, cancelId: 'original-cancel', expectedRevision: 6};
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'durable', scopeRef: 'scope', capabilities: [], submissionEpoch,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
    maxRows: 10, maxBatchRows: 2, maxBatchRetainedValueBytes: 2048}};
const running = () => ({version: 'actql-run-state/0.1', run_id: 'original-run',
  revision: 31,
  status: 'needs_reconciliation', updated_at: '2026-10-07T00:00:00.000Z',
  next_action: {kind: 'reconcile', effects: ['e\u0301\r\n', 'é']},
  control: {revision: 7, cancellation_requested: true, physical_stop: 'unknown'},
  result_available: false, result_availability: {answer: {state: 'unavailable',
    reason: 'not_published', observed_at: '2026-10-07T00:00:00.000Z'}}});
const found = () => ({kind: 'found', requestId: 'saved', ref: {...ref},
  durability: 'durable', lookupExpiresAt: '2099-01-01T00:00:00.000Z'});
const held = () => ({kind: 'held', requestId: 'saved', prepareAttemptId: 'original-attempt',
  state: 'resuming', durability: 'durable', lookupExpiresAt: '2099-01-01T00:00:00.000Z'});
type DeliveryFixture = {
  record: {state: string; delivered_sha256?: string; result_delivery_receipt_cid?: string};
  hostReleaseReceipt: unknown;
};
const delivered: DeliveryFixture = JSON.parse(readFileSync(new URL('../client-wire/fixtures/delivery-attempt.found.json', import.meta.url), 'utf8'));
const streaming = () => {
  const reply = structuredClone(delivered);
  reply.record.state = 'streaming';
  delete reply.record.delivered_sha256;
  delete reply.record.result_delivery_receipt_cid;
  reply.hostReleaseReceipt = null;
  return reply;
};
type Explanation = ReturnType<typeof sdk.explainEffectUncertainty | typeof sdk.explainRequestLookup |
  typeof sdk.explainSubmission | typeof sdk.explainCancellation | typeof sdk.explainDeliveryAttempt |
  typeof sdk.explainRunObservationFailure>;
interface CaptureCase {
  operation: ClientHostOperation;
  reply: () => Record<string, unknown>;
  field: string;
  replacement: unknown;
  error: string;
  invoke: (run: sdk.Execution, client: sdk.Client) => Promise<unknown>;
  explain: (value: unknown) => Explanation;
  failure?: (value: unknown) => Explanation;
}
const cases: CaptureCase[] = [
  ...(['status', 'wait', 'reconcile'] as const).map((operation): CaptureCase => ({operation, reply: running,
    field: 'run_id', replacement: 'replacement-run', error: 'InvalidHostRunState',
    invoke: run => run[operation](), explain: sdk.explainEffectUncertainty,
    failure: sdk.explainRunObservationFailure})),
  {operation: 'lookup-request', reply: found, field: 'ref',
    replacement: {...ref, runDefinitionCid: cid('d')}, error: 'InvalidHostRequestLookup',
    invoke: (_run, client) => client.lookupRequest('saved'), explain: sdk.explainRequestLookup,
    failure: sdk.explainRequestLookup},
  {operation: 'submit-intent', reply: held, field: 'prepareAttemptId', replacement: 'replacement-attempt',
    error: 'SubmissionUnknown', invoke: (_run, client) => client.start({params: {}, stages: []}, {submissionRef: originalSubmission('saved')})
      .catch((error: unknown) => { if (error instanceof sdk.ClientError && error.code === 'RequestHeld') return error; throw error; }),
    explain: sdk.explainSubmission, failure: sdk.explainSubmission},
  {operation: 'cancel', reply: () => ({kind: 'accepted',
    attemptRef: {operation: 'cancel', attemptId: 'capture-invocation'},
    cancellation: {kind: 'accepted', ref: {...ref}, cancelRef: {...cancelRef}, revision: 7}}),
    field: 'kind', replacement: 'already_satisfied', error: 'CancellationUnknown',
    invoke: run => run.cancel({cancelId: 'original-cancel', expectedRevision: 6, attemptId: 'capture-invocation'}), explain: sdk.explainCancellation, failure: sdk.explainCancellation},
  {operation: 'delivery-attempt', reply: streaming, field: 'record', replacement: delivered.record,
    error: 'InvalidHostAttemptLookup', invoke: run => run.result('answer').deliveryAttempt('read-a'),
    explain: sdk.explainDeliveryAttempt},
];
async function fixture(t: TestContext, reply: object) {
  const calls: ClientHostOperation[] = [];
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {
    perform(operation, body) {
      calls.push(operation);
      if (operation === 'connect') return profile;
      if (operation === 'attach') return {ref, durability: 'durable', revision: 1};
      return operation === 'submit-intent' ? heldSubmissionAttempt(body, reply) : reply;
    },
  });
  t.after(() => client.close());
  return {client, run: await client.attach(ref), calls};
}

async function attachmentFixture(t: TestContext, reply: object) {
  const calls: ClientHostOperation[] = [];
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {
    perform(operation, body) {
      calls.push(operation);
      if (operation === 'connect') return profile;
      if (operation === 'attach') return reply;
      throw new Error('UnexpectedOperation');
    },
  });
  t.after(() => client.close());
  return {client, calls};
}

test('attach retains the first observed original Run and admission facts', async t => {
  const reads = {ref: 0, durability: 0, revision: 0};
  const expected = {ref: {...ref}, durability: 'durable', revision: 7};
  const replacements = {ref: {...ref, runDefinitionCid: cid('d')},
    durability: 'volatile', revision: 99};
  const reply = {};
  for (const field of Object.keys(reads) as (keyof typeof reads)[]) Object.defineProperty(reply, field, {
    enumerable: true,
    get() { return ++reads[field] === 1 ? expected[field] : replacements[field]; },
  });
  const f = await attachmentFixture(t, reply);
  const attached = await f.client.attach(ref);
  assert.deepEqual(attached.ref, ref);
  assert.equal(attached.profile.durability, 'durable');
  assert.deepEqual(reads, {ref: 1, durability: 1, revision: 1});
  assert.deepEqual(f.calls, ['connect', 'attach']);
});

test('attach refuses a first foreign Run even when later observations match', async t => {
  let reads = 0;
  const reply = {get ref() {
    return ++reads === 1 ? {...ref, runDefinitionCid: cid('d')} : ref;
  }, durability: 'durable', revision: 7};
  const f = await attachmentFixture(t, reply);
  await assert.rejects(f.client.attach(ref), {code: 'ForeignHostAdmission'});
  assert.equal(reads, 1);
  assert.deepEqual(f.calls, ['connect', 'attach']);
});

test('attach capture failure is a safe refusal before constructing a handle', async t => {
  const reply = {get ref() { throw new Error('private attach getter'); },
    durability: 'durable', revision: 7};
  const f = await attachmentFixture(t, reply);
  await assert.rejects(f.client.attach(ref), error => {
    assert.ok(error instanceof sdk.ClientError);
    assert.equal(error.code, 'InvalidHostAdmission');
    assert.doesNotMatch(JSON.stringify(error), /private attach getter/);
    assert.equal(Object.hasOwn(error, 'cause'), false);
    return true;
  });
  assert.deepEqual(f.calls, ['connect', 'attach']);
});

for (const mutateOriginal of [false, true]) {
  test(`attach admits its snapshot without converting ${mutateOriginal ? 'the captured original' : 'a verification copy'}`, async t => {
    const reply = {ref: {...ref}, durability: 'durable', revision: 7};
    const f = await attachmentFixture(t, reply);
    const clone = globalThis.structuredClone;
    let changed = 0;
    t.mock.method(globalThis, 'structuredClone', (value: typeof reply | undefined) => {
      if (value?.durability === 'durable' && value.revision === 7) {
        changed++;
        if (mutateOriginal) value.ref.runDefinitionCid = cid('d');
        const copy = clone(value);
        copy.ref.runDefinitionCid = cid('d');
        return copy;
      }
      return clone(value);
    });
    const run = await f.client.attach(ref);
    assert.deepEqual(run.ref, ref);
    assert.equal(run.profile.durability, 'durable');
    assert.equal(changed, 0);
    assert.deepEqual(reply.ref, ref);
    assert.deepEqual(f.calls, ['connect', 'attach']);
  });
}

test('attach detaches the admitted Run from subsequent Host response reuse', async t => {
  const reply = {ref: {...ref}, durability: 'durable', revision: 7};
  const f = await attachmentFixture(t, reply);
  const attached = await f.client.attach(ref);
  reply.ref.runDefinitionCid = cid('d');
  reply.durability = 'volatile';
  assert.deepEqual(attached.ref, ref);
  assert.equal(attached.profile.durability, 'durable');
  assert.deepEqual(f.calls, ['connect', 'attach']);
});

test('request cancellation captures the first kind, Run reference and revision once', async t => {
  const expected = {kind: 'accepted', requestId: 'saved', ref: {...ref}, revision: 7};
  const reply = {...expected}, reads = {kind: 0, ref: 0, revision: 0};
  const replacements = {kind: 'already_terminal',
    ref: {...ref, runDefinitionCid: cid('d')}, revision: 99};
  for (const field of Object.keys(reads) as (keyof typeof reads)[]) Object.defineProperty(reply, field, {
    enumerable: true, get() { return ++reads[field] === 1 ? expected[field] : replacements[field]; },
  });
  const f = await fixture(t, reply), answer = await f.client.cancelRequest('saved');
  assert.deepEqual(answer, expected);
  assert.deepEqual(reads, {kind: 1, ref: 1, revision: 1});
  const explanation = sdk.explainRequestCancellation(answer);
  assert.ok(explanation);
  assert.equal(explanation.observation, 'accepted');
  assert.ok('revision' in explanation);
  assert.equal(explanation.revision, 7);
  assert.deepEqual(explanation.next, {operation: 'status', ref});
  assert.ok(Object.isFrozen(answer.ref));
  assert.equal(sdk.explainRequestCancellation(structuredClone(answer)), undefined);
  assert.deepEqual(f.calls, ['connect', 'attach', 'cancel-request']);
});
for (const field of ['kind', 'ref', 'revision']) {
  test(`request cancellation retains uncertainty when the ${field} capture throws`, async t => {
    const reply = {kind: 'accepted', requestId: 'saved', ref: {...ref}, revision: 7};
    let reads = 0;
    Object.defineProperty(reply, field, {enumerable: true,
      get() { reads++; throw new Error('private cancellation getter'); }});
    const f = await fixture(t, reply);
    await assert.rejects(f.client.cancelRequest('saved'), error => {
      assert.ok(error instanceof sdk.ClientError);
      assert.equal(error.code, 'CancellationUnknown');
      const explanation = sdk.explainRequestCancellation(error);
      assert.ok(explanation);
      assert.equal(explanation.observation, 'outcome_unknown');
      assert.equal(explanation.problem, 'response_uninterpretable');
      assert.equal(explanation.next.operation, 'lookupRequest');
      assert.ok(explanation.next.operation === 'lookupRequest');
      assert.equal(explanation.next.requestId, 'saved');
      assert.equal(Object.hasOwn(explanation, 'revision'), false);
      assert.doesNotMatch(JSON.stringify(error), /private cancellation getter/);
      return true;
    });
    assert.equal(reads, 1);
    assert.deepEqual(f.calls, ['connect', 'attach', 'cancel-request']);
  });
}
for (const item of cases) {
  test(`${item.operation}: capture observes response getters once before admission`, async t => {
    const reply = item.reply(), first = reply[item.field];
    let reads = 0, secondReads = 0;
    Object.defineProperty(reply, item.field, {enumerable: true, configurable: true,
      get() { return ++reads === 1 ? first : item.replacement; }});
    if (item.operation === 'cancel') {
      const cancellation = reply.cancellation;
      assert.ok(cancellation && typeof cancellation === 'object');
      Object.defineProperty(cancellation, 'revision', {
        enumerable: true, get() { return ++secondReads === 1 ? 7 : 99; }});
    }
    if (item.operation === 'delivery-attempt') Object.defineProperty(reply, 'hostReleaseReceipt', {
      enumerable: true, get() { return ++secondReads === 1 ? null : delivered.hostReleaseReceipt; }});
    const f = await fixture(t, reply);
    let answer: unknown, failure: unknown;
    try { answer = await item.invoke(f.run, f.client); } catch (error) { failure = error; }
    assert.equal(failure, undefined, '[check-mutation:response-capture-once]');
    assert.equal(reads, 1, '[check-mutation:response-capture-once]');
    if (['cancel', 'delivery-attempt'].includes(item.operation)) assert.equal(secondReads, 1);
    assert.ok(answer && typeof answer === 'object');
    assert.deepEqual(item.operation === 'submit-intent' ? Reflect.get(answer, 'held') : answer, item.reply());
    const view = item.explain(answer);
    assert.ok(view);
    assert.equal(item.explain({...answer}), undefined);
    assert.equal(item.explain(structuredClone(answer)), undefined);
    if (item.operation === 'submit-intent') {
      assert.ok('prepareAttemptId' in view);
      assert.equal(view.prepareAttemptId, 'original-attempt');
      assert.equal(sdk.getSubmissionInput(answer)?.requestId, 'saved');
    } else if (item.operation === 'lookup-request') {
      assert.ok('next' in view);
      assert.deepEqual(view.next, {operation: 'status', ref});
    } else if (item.operation === 'cancel') {
      assert.ok('observation' in view);
      assert.equal(view.observation, 'accepted');
    } else if (item.operation === 'delivery-attempt') {
      assert.ok('observation' in view);
      assert.equal(view.observation, 'delivery_streaming');
      assert.equal(Reflect.get(view, 'hostReleaseReceiptCid'), undefined);
      assert.ok(Object.isFrozen(Reflect.get(answer, 'record')));
    } else {
      assert.ok('effects' in view);
      assert.deepEqual(view.effects, ['e\u0301\r\n', 'é']);
      assert.equal(Object.isFrozen(answer), false);
      const control: unknown = Reflect.get(answer, 'control');
      assert.ok(control && typeof control === 'object');
      Object.assign(control, {revision: 99});
      const originalView = item.explain(answer);
      assert.ok(originalView);
      assert.equal(Reflect.get(originalView, 'controlRevision'), 7);
    }
    assert.deepEqual(f.calls, ['connect', 'attach', item.operation]);
    assert.equal(reads, 1);
  });
  test(`${item.operation}: throwing response getters retain only original uncertainty`, async t => {
    const reply = item.reply(); let reads = 0;
    Object.defineProperty(reply, item.field, {enumerable: true,
      get() { reads++; throw new Error('private getter value'); }});
    const f = await fixture(t, reply);
    await assert.rejects(item.invoke(f.run, f.client), error => {
      assert.ok(error instanceof sdk.ClientError);
      assert.equal(error.code, item.error);
      const view = item.failure?.(error);
      assert.doesNotMatch(JSON.stringify(view ?? null), /private getter value/);
      if (view && 'next' in view) {
        const target = view.next;
        if ('ref' in target && target.ref) assert.deepEqual(target.ref, ref);
        if ('requestId' in target && target.requestId) assert.equal(target.requestId, 'saved');
      }
      return true;
    });
    assert.equal(reads, 1);
    assert.deepEqual(f.calls, ['connect', 'attach', item.operation]);
  });
}

for (const item of cases.filter(value => ['lookup-request', 'submit-intent', 'cancel', 'delivery-attempt'].includes(value.operation))) {
  test(`${item.operation}: captured observation requires no verification clone`, async t => {
    const reply = item.reply(), f = await fixture(t, reply);
    const nativeClone = globalThis.structuredClone;
    const clone = t.mock.method(globalThis, 'structuredClone', (value: object) => {
      if (Object.hasOwn(value, 'connection')) return nativeClone(value);
      assert.fail('Unexpected response verification clone');
    });
    const answer = await item.invoke(f.run, f.client);
    assert.equal(clone.mock.calls.filter(({arguments: [value]}) => !(value !== null && typeof value === 'object' && Object.hasOwn(value, 'connection'))).length, 0);
    assert.ok(item.explain(answer));
    assert.deepEqual(f.calls, ['connect', 'attach', item.operation]);
  });
}
test('held submit captures its branch before the first kind read', async t => {
  const reply = held(); let reads = 0;
  Object.defineProperty(reply, 'kind', {enumerable: true,
    get() { return ++reads === 1 ? 'held' : 'found'; }});
  const f = await fixture(t, reply);
  const heldCase = cases.find(value => value.operation === 'submit-intent');
  assert.ok(heldCase);
  const answer = await heldCase.invoke(f.run, f.client);
  assert.ok(answer instanceof sdk.ClientError);
  assert.equal(answer.code, 'RequestHeld');
  assert.equal(reads, 1);
});
test('Run rejection classification uses the same first captured status', async t => {
  const reply = running(); let reads = 0;
  Object.defineProperty(reply, 'status', {enumerable: true,
    get() { return ++reads === 1 ? 'future-state' : 'running'; }});
  const f = await fixture(t, reply);
  await assert.rejects(f.run.status(), error => {
    assert.ok(error instanceof sdk.ClientError);
    assert.equal(sdk.explainRunObservationFailure(error)?.problem, 'unknown_state');
    return error.code === 'InvalidHostRunState';
  });
  assert.equal(reads, 1);
});
test('Run capture reads shared nested objects once and preserves prototype-named own keys', async t => {
  let reads = 0;
  const availability = {get state() { reads++; return 'unavailable'; },
    reason: 'not_published', observed_at: '2026-10-07T00:00:00.000Z'};
  const reply = running();
  reply.result_availability = Object.create(null);
  for (const key of ['answer', '__proto__']) Object.defineProperty(reply.result_availability, key,
    {value: availability, enumerable: true});
  const f = await fixture(t, reply), answer = await f.run.status();
  assert.equal(reads, 1);
  const captured = answer.result_availability;
  assert.ok(captured);
  assert.equal(Object.hasOwn(captured, '__proto__'), true);
  assert.deepEqual(captured.__proto__, captured.answer);
  assert.equal(Object.getPrototypeOf(captured), Object.prototype);
});
for (const [label, value] of [['undefined', undefined], ['nonfinite', Infinity],
  ['negative zero', -0], ['boxed string', new String('original-run')],
  ['function', () => 'original-run'], ['symbol', Symbol('original-run')], ['bigint', 1n]] as const) {
  test(`Run capture does not normalize malformed ${label} into a string`, async t => {
    const reply = running(); Reflect.set(reply, 'run_id', value);
    const f = await fixture(t, reply);
    await assert.rejects(f.run.status(), error => error instanceof sdk.ClientError && error.code === 'InvalidHostRunState');
  });
}
test('Run capture rejects cyclic data without retaining a raw cause', async t => {
  const reply = running(); Reflect.set(reply, 'next_action', reply);
  const f = await fixture(t, reply);
  await assert.rejects(f.run.status(), error => error instanceof sdk.ClientError && error.code === 'InvalidHostRunState' &&
    !Object.hasOwn(error, 'cause'));
});
test('response capture does not call toJSON to repair malformed data', async t => {
  let calls = 0;
  const reply = running(); Reflect.set(reply, 'run_id', {toJSON() { calls++; return 'original-run'; }});
  const f = await fixture(t, reply);
  await assert.rejects(f.run.status(), error => error instanceof sdk.ClientError && error.code === 'InvalidHostRunState');
  assert.equal(calls, 0);
});

for (const method of ['every', 'map']) {
  test(`Run capture refuses an own array ${method} without invoking it`, async t => {
    let calls = 0;
    const reply = running();
    Reflect.set(reply.next_action.effects, method, () => { calls++; return method === 'every' ? true : []; });
    const f = await fixture(t, reply);
    await assert.rejects(f.run.status(), error => error instanceof sdk.ClientError && error.code === 'InvalidHostRunState');
    assert.equal(calls, 0);
  });
}
