import test from 'node:test';
import assert from 'node:assert/strict';
import {sourceTransportLimits} from '../physical-capacity.mjs';
import {validateLimits} from '../session.mjs';
import {provisionComputeDatabase} from './compute-database.fixture.mjs';

const limits = { memoryBytes: 1000, maxTransportBytes: 10, maxCells: 2,
  maxColumns: 3, maxParameters: 4, maxSqlBytes: 5, maxRows: 2, threads: 1 };

test('Source receiver window funds actual batches without changing cumulative policy', () => {
  const supplied = {maxRows: 10000, maxCells: 100000, maxTransportBytes: 10000000,
    maxSqlBytes: 10000, maxParameters: 100, maxColumns: 100,
    memoryBytes: 128 * 1024 * 1024, threads: 1};
  const bounded = sourceTransportLimits(supplied, 100, 100000);
  assert.deepEqual(bounded, {...supplied, maxChunkRows: 100, maxChunkBytes: 100000});
  assert.equal(Object.isFrozen(bounded), true);
  assert.equal(Object.hasOwn(supplied, 'maxChunkRows'), false);
  const broader = {...supplied, maxRows: 1000000, maxCells: 1000000, maxTransportBytes: 100000000};
  assert.deepEqual(sourceTransportLimits(broader, 100, 100000),
    {...broader, maxChunkRows: 100, maxChunkBytes: 100000});
});

test('Source receiver window preserves tighter explicit batch bounds and refuses invalid DATA', () => {
  const small = sourceTransportLimits(limits, 100, 100000);
  assert.deepEqual(small, {...limits, maxChunkRows: 2, maxChunkBytes: 10});
  for (const selected of [{maxChunkRows: 1}, {maxChunkBytes: 5}, {maxChunkRows: 1, maxChunkBytes: 5}]) {
    assert.deepEqual(sourceTransportLimits({...limits, ...selected}, 100, 100000),
      {...limits, maxChunkRows: 2, maxChunkBytes: 10, ...selected});
  }
  for (const empty of [{maxRows: 0}, {maxTransportBytes: 0}, {maxRows: 0, maxTransportBytes: 0}]) {
    for (const explicit of [{}, {maxChunkRows: 1, maxChunkBytes: 5}]) {
      const supplied = {...limits, ...empty, ...explicit};
      const unchanged = sourceTransportLimits(supplied, 0, 0);
      assert.deepEqual(unchanged, supplied);
      assert.equal(Object.isFrozen(unchanged), true);
    }
  }
  for (const invalid of [0, -1, 0.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]) {
    assert.throws(() => sourceTransportLimits(limits, invalid, 100000), {code: 'InvalidLimits'});
    assert.throws(() => sourceTransportLimits(limits, 100, invalid), {code: 'InvalidLimits'});
  }
});

test('provider preflight freezes all transport settings before any start or settlement', async () => {
  const source = { ...limits, cancelWaitMs: 0 };
  const fixed = validateLimits(source);
  source.threads = 0;
  assert.equal(fixed.threads, 1);
  assert.equal(Object.isFrozen(fixed), true);
  const events: unknown[] = [];
  assert.equal(validateLimits({...limits, maxTransportBytes: Number.MAX_SAFE_INTEGER}).maxTransportBytes,
    Number.MAX_SAFE_INTEGER);
  const invalidLimits = [{ threads: 0 }, { maxRows: -1 }, { cancelWaitMs: -1 }, { memoryBytes: 0 },
    ...[-1, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1].map(maxCells => ({maxCells}))];
  for (const invalid of invalidLimits) {
    await assert.rejects(provisionComputeDatabase({ ...limits, ...invalid }, {
      started() { events.push('started'); },
      settled(value: unknown) { events.push(value); },
    }), { code: 'InvalidLimits' });
  }
  assert.deepEqual(events, []);
});
