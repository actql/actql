import assert from 'node:assert/strict';
import test from 'node:test';
import {createResultFactory} from './internal/result-read.mjs';

const hostLimits = Object.freeze({
  maxRows: 2097152,
  maxRetainedValueBytes: 536870912,
  maxReadWireBytes: 2147483646,
  maxRowWireBytes: 2147483646,
  maxRowRetainedValueBytes: 536870912,
  maxBatchRows: 1000,
  maxBatchRetainedValueBytes: 10485760,
});
type Factory = Parameters<typeof createResultFactory>;
type Row = Record<string, unknown>;

const ref: Factory[0]['ref'] = Object.freeze({namespaceId: 'collection-fixture',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`, runDefinitionCid: `sha256:${'b'.repeat(64)}`});
function delivered(count: number, {limits = hostLimits, row = n => ({n})}:
  {limits?: Factory[0]['limits']; row?: (n: number) => Row} = {}) {
  const stats = {opened: 0, pulled: 0, returned: 0, closed: 0};
  const activeReaders: Factory[2]['activeReaders'] = new Set();
  const readerCleanups: Factory[2]['readerCleanups'] = new Set();
  const lookupContext = {endpoint: 'actql:embedded', scopeRef: ref.authorityScopeCid};
  const factory = createResultFactory({ref, limits, typedRows: true, lookupContext}, {
    async runRequest(operation, _body, signal) {
      assert.equal(operation, 'read'); stats.opened++;
      return {kind: 'rows', frames: {
        async *[Symbol.asyncIterator]() {
          try {
            for (let n = 0; n < count; n++) {
              signal?.throwIfAborted();
              const value = row(n); stats.pulled++;
              yield {value, byteLength: Buffer.byteLength(JSON.stringify(value))};
            }
          } finally {stats.returned++;}
        },
      }, async close() {stats.closed++;}};
    }, responseValue: value => value,
  }, {activeReaders, readerCleanups}, () => ({ref}) as ReturnType<Factory[3]>);
  return {result: factory('answer'), stats, activeReaders, readerCleanups};
}
function closed(f: ReturnType<typeof delivered>) {
  assert.equal(f.stats.returned, 1); assert.equal(f.stats.closed, 1);
  assert.equal(f.activeReaders.size, 0); assert.equal(f.readerCleanups.size, 0);
}

for (const count of [9999, 10000, 10001, 100000]) {
  test(`collection reads all ${count} independent small rows within the actual selected budget`, async () => {
    const f = delivered(count);
    const rows = await (count === 10001 ? f.result.all({maxRows: count}) : f.result.all());
    assert.equal(rows.length, count);
    for (let n = 0; n < count; n++) assert.deepEqual(rows[n], {n});
    assert.equal(f.stats.pulled, count); closed(f);
  });
}

test('collection accepts a larger caller ceiling for one row without enlarging the Host budget', async () => {
  const f = delivered(1);
  assert.deepEqual(await f.result.all({maxRows: 10001}), [{n: 0}]); closed(f);
  const g = delivered(1), limits = hostLimits;
  await assert.rejects(g.result.all({maxRows: limits.maxRows + 1}), {code: 'InvalidReadLimit'});
  await assert.rejects(g.result.all({maxRetainedValueBytes: limits.maxRetainedValueBytes + 1}), {code: 'InvalidReadLimit'});
  assert.equal(g.stats.opened, 0);
});

test('collection preserves a smaller caller row limit and its first cleanup', async () => {
  const f = delivered(10001);
  await assert.rejects(f.result.all({maxRows: 7}), {code: 'ResultRetainedLimit'});
  assert.equal(f.stats.pulled, 8); closed(f);
});

test('collection preserves wire, per-row decoded and raw-before-validator byte protection', async () => {
  const wire = delivered(3);
  await assert.rejects(wire.result.all({maxWireBytes: 20}), {code: 'ResultWireLimit'}); closed(wire);
  const huge = delivered(1, {row: () => ({cells: new Array(20000).fill(0)})});
  await assert.rejects(huge.result.all({maxRowRetainedValueBytes: 1024 * 1024}), {code: 'ResultRowRetainedLimit'}); closed(huge);
  let validated = 0;
  const raw = delivered(2, {row: () => ({text: 'x'.repeat(300)})});
  const schema = {'~standard': {version: 1 as const, vendor: 'test', validate(value: unknown) {
    validated++; assert(value !== null && typeof value === 'object');
    Reflect.deleteProperty(value, 'text'); return {value: null};
  }}};
  await assert.rejects(raw.result.all(schema, {maxRetainedValueBytes: 600}), {code: 'ResultRetainedLimit'});
  assert.equal(validated, 1); closed(raw);
});

test('collection byte ceiling does not become a total row or batch stream ceiling', async () => {
  const limits = {...hostLimits, maxRows: 8, maxRetainedValueBytes: 2048,
    maxRowRetainedValueBytes: 2048, maxBatchRetainedValueBytes: 2048};
  for (const kind of ['rows', 'batches'] as const) {
    const f = delivered(100, {limits}); let n = 0;
    for await (const value of f.result[kind]()) {
      const rows = kind === 'rows' ? [value] : value;
      assert(Array.isArray(rows));
      for (const row of rows) assert.deepEqual(row, {n: n++});
    }
    assert.equal(n, 100); closed(f);
  }
});

test('collection policy keeps early break and cancel on the same original reader', async () => {
  const f = delivered(10001);
  for await (const row of f.result.rows()) {assert.deepEqual(row, {n: 0}); break;}
  assert.equal(f.stats.pulled, 1); closed(f);
  const g = delivered(10001), controller = new AbortController();
  const reason = new Error('caller cancellation');
  const schema = {'~standard': {version: 1 as const, vendor: 'test', validate(row: unknown) {
    controller.abort(reason); return {value: row};
  }}};
  await assert.rejects(g.result.all(schema, {signal: controller.signal}));
  assert.equal(g.stats.pulled, 1); closed(g);
});


test('same negotiated parent permits a Result beyond legacy total and row wire caps while explicit narrowing still refuses', async () => {
  const text = 'x'.repeat(11 * 1024 * 1024);
  const f = delivered(1, {row: () => ({text})});
  assert.deepEqual(await f.result.all(), [{text}]); closed(f);
  const narrow = delivered(1, {row: () => ({text})});
  await assert.rejects(narrow.result.all({maxWireBytes: 10 * 1024 * 1024}), {code: 'ResultWireLimit'});
  closed(narrow);
});
