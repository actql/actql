import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {inspect} from 'node:util';
import {ClientError, explainReadFailure, formatReadFailure, explainDeliveryAttempt} from '../../packages/sdk/index.mjs';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
import {publicClientErrorReply} from './client-error-reply.mjs';

const found = JSON.parse(readFileSync(new URL(
  '../../packages/client-wire/fixtures/delivery-attempt.found.json', import.meta.url), 'utf8'));
const ref = {namespaceId: 'namespace', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: found.attempt.run_definition_cid};
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'principal', capabilities: [],
  limits: {maxReadWireBytes: 65536, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 65536,
    maxRows: 256, maxBatchRows: 16, maxBatchRetainedValueBytes: 8192}};

async function installed(t, frames, lookup, close) {
  const operations = [];
  let attemptId;
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation, body) {
      operations.push(operation);
      if (operation === 'connect') return profile;
      if (operation === 'attach') return {ref, durability: 'volatile', revision: 1};
      if (operation === 'delivery-attempt') return lookup();
      assert.equal(operation, 'read');
      attemptId = body.attemptId;
      return {kind: 'rows', frames: frames(), close};
    },
  });
  t.after(() => client.close());
  return {result: (await client.attach(ref)).result('answer'), operations, client,
    endpoint: 'actql:embedded', attemptId: () => attemptId};
}

function* values(count) {
  for (let value = 1; value <= count; value++) {
    yield {value: {value}, byteLength: Buffer.byteLength(JSON.stringify({value}))};
  }
}

function assertReadExplanation(f, failure, attemptId, rowsYielded, observation = 'read_incomplete', cleanupUnknown = false) {
  const operations = [...f.operations];
  const quantity = `${rowsYielded} ${rowsYielded === 1 ? 'row' : 'rows'}`;
  const expected = {observation, ...(cleanupUnknown ? {cleanup: 'unknown'} : {}), attemptId, rowsYielded,
    summary: observation === 'cleanup_unknown'
      ? `Reader cleanup could not be confirmed after returning ${quantity}.`
      : `This read stopped after returning ${quantity}.`,
    hint: 'Keep this read reference. Look it up before deciding whether to open a new read from the beginning.',
    next: {operation: 'deliveryAttempt', ref, resultName: 'answer', attemptId,
      lookupContext: {endpoint: f.endpoint, scopeRef: 'principal'}},
  };
  const explanation = explainReadFailure(failure);
  for (const format of ['text', 'html', 'json']) {
    const output = formatReadFailure(failure, {format});
    assert.ok(output);
    assert.doesNotMatch(output, /private-result-fragment|private-delivery-secret|scoped-token/u);
    if (format === 'json') assert.deepEqual(JSON.parse(output).explanation, expected,
      '[check-mutation:operation-read-public-format]');
  }
  assert.deepEqual(explanation, expected, '[check-mutation:read-explanation]');
  assert.deepEqual(explainReadFailure(failure, {locale: 'ja'}), {...expected,
    summary: observation === 'cleanup_unknown'
      ? `${rowsYielded}行を返した後のreader cleanupを確認できません。`
      : `この読み取りは${rowsYielded}行を返した後で停止しました。`,
    hint: 'この読み取り参照を保持してください。先頭から新しく読み取るか判断する前に、元の参照で状態を確認してください。'},
  '[check-mutation:operation-read-public-locale]');
  assert.equal(explainReadFailure(failure, {get locale() {throw new Error('private-locale');}}), explanation);
  assert.equal(Object.isFrozen(explanation), true);
  assert.equal(Object.isFrozen(explanation.next), true);
  assert.equal(Object.isFrozen(explanation.next.ref), true);
  assert.equal(Object.isFrozen(explanation.next.lookupContext), true);
  assert.equal(explainReadFailure({...failure}), undefined, '[check-mutation:read-explanation-custody]');
  assert.equal(explainReadFailure(new ClientError(failure.code, {...failure})), undefined);
  failure.code = 'Succeeded';
  failure.message = 'Read completed successfully';
  failure.rowsYielded = 0;
  failure.attemptId = 'edited-read-attempt';
  assert.deepEqual(explainReadFailure(failure), expected, '[check-mutation:read-explanation]');
  assert.deepEqual(f.operations, operations);
  assert.doesNotMatch(JSON.stringify(explanation), /private-result-fragment|private-delivery-secret|scoped-token/u);
}

// Literal malformed row shapes and expected counts are independent of decoding.
const invalidRows = [
  {value: null},
  {value: false},
  {value: true},
  {value: 0},
  {value: 42},
  {value: ''},
  {value: 'private-result-fragment'},
  {value: []},
  {value: [{value: 2}]},
];




for (const operation of ['rows', 'all']) {
  test(`Local SDK ${operation} refuses non-object rows before yielding`, async t => {
    for (const invalid of invalidRows) {
      const f = await installed(t, async function* () {
        yield* values(1);
        yield {...invalid, byteLength: Buffer.byteLength(JSON.stringify(invalid.value))};
        yield* values(1);
      });
      const reader = operation === 'rows' ? f.result.rows() : undefined;
      const returned = [];
      await assert.rejects(async () => {
        if (reader) for await (const row of reader) returned.push(row);
        else returned.push(...await f.result.all());
      }, error => {
        assert.equal(error.code, 'InvalidResultFrame', '[check-mutation:read-row-shape]');
        assert.equal(error.rowsYielded, reader ? 1 : 0, '[check-mutation:read-row-count]');
        assert.equal(error.attemptId, f.attemptId());
        assert.doesNotMatch(inspect(error, {showHidden: true, depth: 8}), /private-result-fragment/u);
        return true;
      });
      assert.deepEqual(returned, reader ? [{value: 1}] : []);
      if (reader) assert.equal(reader.state(), 'prefix', '[check-mutation:read-row-state]');
      assert.deepEqual(f.operations, ['connect', 'attach', 'read']);
    }
  });

  test(`Local SDK ${operation} retains the original attempt through terminal cleanup failure`, async t => {
    let blocked = true, cleanups = 0;
    const f = await installed(t, async function* () {
      yield* values(121);
      const {code, status} = publicClientErrorReply(new Error('private-delivery-secret'));
      throw new ClientError(code, {status});
    }, undefined, async () => {
      cleanups++;
      if (blocked) throw new Error('RecordUnavailable');
    });
    const reader = operation === 'rows' ? f.result.rows() : undefined;
    const returned = [];
    try {
      await assert.rejects(async () => {
        if (reader) for await (const row of reader) returned.push(row);
        else returned.push(...await f.result.all());
      }, failure => {
        assert.equal(failure.code, 'ClientHostFailure', '[check-mutation:local-outcome]');
        assert.equal(failure.rowsYielded, reader ? 121 : 0);
        assert.equal(failure.attemptId, f.attemptId());
        assert.doesNotMatch(inspect(failure, {showHidden: true, depth: 8}), /private-delivery-secret/u);
        assertReadExplanation(f, failure, f.attemptId(), reader ? 121 : 0, 'read_incomplete', true);
        return true;
      });
      assert.equal(returned.length, reader ? 121 : 0);
      if (reader) assert.equal(reader.state(), 'prefix');
      await assert.rejects(f.client.close(), {code: 'ClientCleanupPending'});
    } finally { blocked = false; }
    const before = cleanups;
    await f.client.close();
    assert.equal(cleanups, before + 1);
    assert.deepEqual(f.operations, ['connect', 'attach', 'read']);
  });
}

for (const [operation, count] of [['rows', 120], ['batches', 112]]) {
  test(`Local SDK ${operation} counts only rows returned before interruption`, async t => {
    const f = await installed(t, async function* () {
      yield* values(120);
      throw Error('private-delivery-secret');
    });
    const reader = f.result[operation]({maxBatchRows: 16});
    const returned = [];
    await assert.rejects(async () => {
      for await (const item of reader) returned.push(...(operation === 'rows' ? [item] : item));
    }, failure => {
      assert.equal(failure.rowsYielded, count);
      assert.equal(failure.attemptId, reader.attemptId);
      assertReadExplanation(f, failure, reader.attemptId, count);
      return true;
    });
    assert.deepEqual(returned, Array.from({length: count}, (_, index) => ({value: index + 1})));
    assert.equal(reader.state(), 'prefix');
    assert.equal(reader.rowsYielded(), count);
    assert.deepEqual(f.operations, ['connect', 'attach', 'read']);
  });
}

test('Local SDK counts all 121 rows on exhaustion', async t => {
  const f = await installed(t, async function* () {yield* values(121);});
  const reader = f.result.rows();
  assert.equal((await Array.fromAsync(reader)).length, 121);
  assert.equal(reader.rowsYielded(), 121);
  assert.equal(reader.state(), 'complete');
  assert.deepEqual(f.operations, ['connect', 'attach', 'read']);
});

test('delivery lookup detaches reused record containers before a later success', async t => {
  const reused = structuredClone(found);
  reused.record.state = 'streaming';
  reused.record.confirmed_byte_count = 0;
  delete reused.record.delivered_sha256;
  delete reused.record.result_delivery_receipt_cid;
  reused.hostReleaseReceipt = null;
  const f = await installed(t, undefined, () => reused);
  const pending = await f.result.deliveryAttempt('read-a');
  Object.assign(reused.record, found.record);
  reused.hostReleaseReceipt = structuredClone(found.hostReleaseReceipt);
  const completed = await f.result.deliveryAttempt('read-a');
  assert.equal(explainDeliveryAttempt(completed).observation, 'host_delivery_succeeded');
  assert.equal(explainDeliveryAttempt(pending).observation, 'delivery_streaming');
  assert.equal(pending.record.state, 'streaming', '[check-mutation:delivery-lookup-snapshot]');
  assert.equal(pending.hostReleaseReceipt, null);
  assert.equal(Object.isFrozen(pending.record), true, '[check-mutation:delivery-lookup-freeze]');
  assert.equal(Object.isFrozen(completed.attempt), true);
  assert.equal(Object.isFrozen(completed.hostReleaseReceipt), true);
  assert.equal(Object.isFrozen(reused.record), false, '[check-mutation:delivery-lookup-detached]');
  assert.throws(() => {pending.record.state = 'succeeded';}, TypeError);
  assert.deepEqual(f.operations, ['connect', 'attach', 'delivery-attempt', 'delivery-attempt']);
});

for (const fault of ['invalid field supplied at lookup boundary', 'lookup record cannot be captured']) {
  test(`local: delivery lookup rejects ${fault}`, async t => {
    const f = await installed(t, undefined, () => {
      const value = structuredClone(found);
      if (fault === 'invalid field supplied at lookup boundary') {
        return {...value, record: {...value.record, observed_at: 42}};
      }
      return new Proxy(value, {get(target, key, receiver) {
        if (key === 'record') throw new Error('private-lookup-capture-failure');
        return Reflect.get(target, key, receiver);
      }});
    });
    let failure;
    try {await f.result.deliveryAttempt('read-a');} catch (error) {failure = error;}
    assert.equal(failure?.code, 'InvalidHostAttemptLookup', '[check-mutation:delivery-lookup-admission]');
    assert.deepEqual(f.operations, ['connect', 'attach', 'delivery-attempt']);
  });
}

for (const representation of ['getter', 'Proxy']) {
  test(`local: delivery lookup captures the original ${representation} data`, async t => {
    let reads = 0, observedAt;
    const f = await installed(t, undefined, () => {
      const value = structuredClone(found);
      observedAt = value.record.observed_at;
      if (representation === 'Proxy') return new Proxy(value, {
        get(target, key) { if (key === 'record') reads++; return Reflect.get(target, key); },
      });
      Object.defineProperty(value.record, 'observed_at', {enumerable: true,
        get() { return ++reads === 1 ? observedAt : 42; }});
      return value;
    });
    const answer = await f.result.deliveryAttempt('read-a');
    assert.equal(reads, 1);
    assert.equal(answer.record.observed_at, observedAt);
    assert.equal(explainDeliveryAttempt(answer).observation, 'host_delivery_succeeded');
    assert.deepEqual(f.operations, ['connect', 'attach', 'delivery-attempt']);
  });
}
