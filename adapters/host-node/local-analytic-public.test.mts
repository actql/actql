import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {setTimeout as delay} from 'node:timers/promises';
import {prepareSourceNodeClient} from './fixtures/source-node-client.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
const {open} = await prepareSourceNodeClient({assemble: true, duckdb: false});

test('ordinary Local SQL evaluates Window functions with installed finite policy', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-local-analytic-'));
  const directory = join(root, 'state');
  await adoptNativeLocalForTest({directory});
  const client = await open({stateDir: directory});
  try {
    const prefix = 'WITH t AS (SELECT 1 AS id, 3 AS v UNION ALL SELECT 2 AS id, 5 AS v) ';
    assert.deepEqual(await client.sql(prefix + 'SELECT id, SUM(v) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS total FROM t').all(),
      [{id: 1, total: 3}, {id: 2, total: 8}]);
    assert.deepEqual(await client.sql(prefix + 'SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS n FROM t').all(),
      [{id: 1, n: 1}, {id: 2, n: 2}]);
    assert.deepEqual(await client.sql('SELECT 9 AS healthy').all(), [{healthy: 9}]);
  } finally {
    await client.close();
    await rm(root, {recursive: true, force: true});
  }
});

test('ordinary Local status keeps the same published revision after reattach', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-local-status-'));
  const directory = join(root, 'state');
  await adoptNativeLocalForTest({directory});
  const client = await open({stateDir: directory});
  let reopened: Awaited<ReturnType<typeof open>> | undefined;
  try {
    const run = await client.startSource('SELECT 9 AS healthy', {
      format: 'sql', submissionRef: client.newSubmission({nonce: 'status-original'}),
    });
    const terminal = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(terminal.status, 'succeeded');
    const first = await run.status();
    assert.equal(first.status, 'succeeded');
    assert.equal(first.result_available, true);
    assert.equal(first.run_id, terminal.run_id);
    await client.close();

    reopened = await open({stateDir: directory});
    const original = await reopened.attach(run.ref);
    const retained = await original.status();
    assert.equal(retained.run_id, first.run_id);
    assert.equal(retained.status, 'succeeded');
    assert.equal(retained.result_available, true);
    assert.equal(retained.revision, first.revision);
    await delay(5);
    const before = Date.now();
    const repeated = await original.status();
    const observation = repeated.result_availability.main;
    assert.ok(observation);
    const sampledAt = Date.parse(observation.observed_at);
    assert.ok(before <= sampledAt && sampledAt <= Date.now());
    assert.equal(repeated.updated_at, observation.observed_at);
    assert.deepEqual(repeated, {
      ...retained,
      updated_at: observation.observed_at,
      result_availability: {...retained.result_availability,
        main: {...retained.result_availability.main, observed_at: observation.observed_at}},
    });
    assert.deepEqual(await original.result('main').all(), [{healthy: 9}]);
    await reopened.close();
  } finally {
    await client.close();
    await reopened?.close();
    await rm(root, {recursive: true, force: true});
  }
});
