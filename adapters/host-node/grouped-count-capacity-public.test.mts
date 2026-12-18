import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {open} from '../../packages/node/index.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {groupedCountCapacityProgram, groupedCountCapacityRows}
  from '../../scripts/fixtures/relation-count-capacity.mjs';

test('public Local publishes scalar count groups within its unchanged capacity policy', async () => {
  const testRoot = await mkdtemp(join(tmpdir(), 'actql-grouped-count-capacity-'));
  const stateDir = join(testRoot, 'state');
  await adoptNativeLocalForTest({directory: stateDir});
  const db = await open({stateDir});
  const input = 'FROM (SELECT 1 AS x UNION ALL SELECT 1 AS x UNION ALL SELECT 2 AS x)';
  try {
    for (const [query, expected] of [
      [`SELECT x, COUNT(*) AS n ${input} GROUP BY x HAVING COUNT(*) > 1`, [{x: 1, n: 2}]],
      [`SELECT x, COUNT(*) AS n ${input} GROUP BY x ORDER BY x`, [{x: 1, n: 2}, {x: 2, n: 1}]],
      [`SELECT COUNT(*) AS n ${input}`, [{n: 3}]],
      [`SELECT x, COUNT(*) AS n ${input} GROUP BY x HAVING x = 1`, [{x: 1, n: 2}]],
      [`SELECT x, COUNT(*) AS n ${input} GROUP BY x HAVING COUNT(*) > 1`, [{x: 1, n: 2}]],
      ['SELECT 7 AS v', [{v: 7}]],
    ] as const) {
      assert.deepEqual(await db.sql(query, undefined, {signal: AbortSignal.timeout(20000)}).all(), expected, query);
    }
  } finally {
    await db.close();
    await rm(testRoot, {recursive: true, force: true});
  }
});


test('public Local counts all and non-null rows across 5,000 grouped inputs', async () => {
  const testRoot = await mkdtemp(join(tmpdir(), 'actql-grouped-count-index-'));
  const stateDir = join(testRoot, 'state');
  let db: Awaited<ReturnType<typeof open>> | undefined;
  try {
    await adoptNativeLocalForTest({directory: stateDir});
    db = await open({stateDir});
    const run = await db.start(groupedCountCapacityProgram());
    const state = await run.wait({signal: AbortSignal.timeout(20_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const ref = run.ref;
    await db.close(); db = undefined;
    db = await open({stateDir});
    const saved = await db.attach(ref);
    assert.deepEqual(await saved.result('answer').all(), groupedCountCapacityRows);
  } finally {
    try {await db?.close();}
    finally {await rm(testRoot, {recursive: true, force: true});}
  }
});
