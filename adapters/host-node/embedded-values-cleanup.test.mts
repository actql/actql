import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {open} from '../../packages/node/index.mjs';
import {rowsFor} from './fixtures/values-cleanup-contention.fixture.mjs';

const exec = promisify(execFile);
const fixture = fileURLToPath(new URL('./fixtures/values-cleanup-contention.fixture.mjs', import.meta.url));
const valuesProgram = (rows: readonly Readonly<Record<string, unknown>>[]) => ({
  version: 'actql/0.1', id: 'finite-values-cleanup',
  stages: [{id: 'main', inputs: {}, steps: [{as: 'orders', values: {
    schema: {customer_id: {type: 'number', nullable: false},
      amount: {type: 'number', nullable: false}, quantity: {type: 'number', nullable: false},
      region: {type: 'string', nullable: false}}, rows,
  }}], results: {rows: {from: 'orders', fields: ['customer_id', 'amount', 'quantity', 'region']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}},
});

for (const n of [100, 500, 1000]) for (const read of [false, true]) {
  test(`finite Values ${n} closes and reopens original Result, read=${read}`, async () => {
    const stateDir = await mkdtemp(join(tmpdir(), 'actql-values-cleanup-'));
    const client = await open({stateDir, installation: {valuesMaxRows: 2000}});
    let closed = false, reopenedClosed = false;
    try {
      const expected = rowsFor(n);
      const run = await client.start(valuesProgram(expected));
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      if (read) assert.deepEqual(await run.result('answer').all(), expected);
      await client.close();
      closed = true;
      // A fresh process can only attach to the original saved Run. No start,
      // source preparation or Compute callback exists in this consumer.
      const {stdout} = await exec(process.execPath, [fixture, 'saved-values'], {
        env: {...process.env, CLEANUP_STATE: stateDir,
          CLEANUP_REF: JSON.stringify(run.ref), CLEANUP_ROWS: String(n)}, timeout: 15000,
      });
      assert.equal(stdout.trim(), String(n));
      reopenedClosed = true;
    } finally {
      if (!closed) await client.close().catch(() => {});
      // A failing cleanup retains its test-owned store for diagnosis; never
      // remove a pending exclusion to make a reopen assertion pass.
      if (closed && reopenedClosed) await rm(stateDir, {recursive: true, force: true});
    }
  });
}

test('genuine pending Values read retains store exclusion across processes', async () => {
  const {stdout} = await exec(process.execPath,
    ['--experimental-test-module-mocks', fixture, 'contention'], {timeout: 30000});
  const observed = stdout.split('\n').find(line => line.startsWith('{"pendingRead"'));
  assert.ok(observed);
  assert.deepEqual(JSON.parse(observed), {pendingRead: true, busy: true,
    originalReleased: true, reopenedOriginalRows: 500, registrations: 1});
});
