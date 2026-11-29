import assert from 'node:assert/strict';
import {AsyncLocalStorage} from 'node:async_hooks';
import {setImmediate} from 'node:timers/promises';
import {sourceQuery} from '../source-query.mjs';
import {ClientError} from '../internal/errors.mjs';
import {createResultFactory} from '../internal/result-read.mjs';
import type {Execution, Result, RunReference, RunState} from '../index.mjs';

const calls = {start: 0, wait: 0, read: 0};
const context = {original: 'query-observation'};
const storage = new AsyncLocalStorage<typeof context>();
const ref: RunReference = {namespaceId: 'original-query', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
let result: Result;
// This diagnostic supplies only the two operations a short query calls.
const execution = {
  ref,
  async wait(): Promise<RunState> {
    calls.wait++;
    await setImmediate();
    return {version: 'actql-run-state/0.1', run_id: 'original-query', revision: 1,
      status: 'succeeded', updated_at: '2026-10-21T00:00:00.000Z',
      next_action: {kind: 'read_result', results: ['answer']}, result_available: true,
      result_availability: {answer: {state: 'available', reason: 'confirmed_present',
        observed_at: '2026-10-21T00:00:00.000Z'}}};
  },
  result(name: string) {
    assert.equal(name, 'answer');
    return result;
  },
} satisfies Pick<Execution, 'ref' | 'wait' | 'result'>;
const original = execution as Execution;
result = createResultFactory({ref, lookupContext: {endpoint: 'inprocess', scopeRef: 'original-query'}, typedRows: true,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}},
{async runRequest(operation) {
  assert.equal(operation, 'read');
  assert.strictEqual(storage.getStore(), context);
  calls.read++;
  await setImmediate();
  assert.strictEqual(storage.getStore(), context);
  return {kind: 'rows', frames: (async function* () {
    await setImmediate();
    assert.strictEqual(storage.getStore(), context);
    yield {value: {id: 1}, byteLength: 9};
  })()};
},
responseValue() {assert.fail('Expected a typed row frame');}},
{activeReaders: new Set(), readerCleanups: new Set()}, () => original)('answer');

const query = sourceQuery(() => {
  calls.start++;
  return Promise.resolve(original);
}, ClientError, () => undefined, () => {}, 'sql', 'SELECT 1 AS id', undefined,
{requestId: 'original-query'});
assert(query instanceof Promise);
for (const name of ['requestId', 'all', 'one', 'scalar']) {
  const descriptor = Object.getOwnPropertyDescriptor(query, name);
  assert.ok(descriptor);
  assert.equal(descriptor.writable, false);
  assert.equal(descriptor.configurable, false);
}
await storage.run(context, async () => {
  assert.deepEqual(await query.all(), [{id: 1}]);
  assert.strictEqual(await query, result);
  assert.strictEqual(await Promise.resolve(query), result);
  assert.strictEqual(await query.finally(() => {}), result);
  assert.equal(query.requestId, 'original-query');
});
assert.deepEqual(calls, {start: 1, wait: 1, read: 1});
storage.disable();
console.log('original-query-context-complete');
