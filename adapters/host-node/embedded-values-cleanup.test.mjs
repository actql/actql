import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {promisify} from 'node:util';
import test from 'node:test';
import {connect, open} from '../../packages/node/index.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';

const exec = promisify(execFile);
const entry = new URL('../../packages/node/index.mjs', import.meta.url).href;
const rowsFor = n => Array.from({length: n}, (_, i) => ({
  customer_id: i % 100, amount: (i * 17) % 100 + 1, quantity: i % 5 + 1,
  region: ['central', 'east', 'north', 'south', 'west'][i % 5],
}));
const valuesProgram = rows => ({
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
    const directory = await mkdtemp(join(await realpath(tmpdir()), 'actql-values-cleanup-'));
    const stateDir = join(directory, 'host');
    await adoptValuesHost(stateDir, {resultNames: ['answer'], valuesMaxRows: 2000});
    const client = await open({stateDir});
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
      const {stdout} = await exec(process.execPath, ['--input-type=module', '--eval', `
        import assert from 'node:assert/strict';
        import {open} from ${JSON.stringify(entry)};
        const client = await open({stateDir: process.env.CLEANUP_STATE});
        try {
          const ref = JSON.parse(process.env.CLEANUP_REF);
          const run = await client.attach(ref);
          assert.deepEqual(run.ref, ref);
          const expected = (${rowsFor.toString()})(Number(process.env.CLEANUP_ROWS));
          assert.deepEqual(await run.result('answer').all(), expected);
          console.log(expected.length);
        } finally { await client.close(); }
      `], {env: {...process.env, CLEANUP_STATE: stateDir,
        CLEANUP_REF: JSON.stringify(run.ref), CLEANUP_ROWS: String(n)}, timeout: 15000});
      assert.equal(stdout.trim(), String(n));
      reopenedClosed = true;
    } finally {
      if (!closed) await client.close().catch(() => {});
      // A failing cleanup retains its test-owned store for diagnosis; never
      // remove a pending exclusion to make a reopen assertion pass.
      if (closed && reopenedClosed) await rm(directory, {recursive: true, force: true});
    }
  });
}

test('committed Values delivery allows a second Local process while the first cursor streams', async () => {
  const scratch = await createOwnedScratch({parent: await realpath(tmpdir()),
    prefix: 'actql-values-streaming-', label: 'original committed Values delivery'});
  const stateDir = join(scratch.path, 'host');
  await adoptValuesHost(stateDir, {resultNames: ['answer'], valuesMaxRows: 2000});
  const enlargeRows = rows => rows.map(row => ({...row, region: row.region.repeat(12)}));
  const rows = enlargeRows(rowsFor(500));
  const starts = [];
  let client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: stateDir, authorization: {
      observe(operation, {ref}) {if (operation === 'physical_start_reserved') starts.push(ref);},
    }}});

  try {
    const run = await client.start(valuesProgram(rows));
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    const readInAnotherProcess = async attemptId => {
      const {stdout} = await exec(process.execPath, ['--input-type=module', '--eval', `
        import assert from 'node:assert/strict';
        import {open} from ${JSON.stringify(entry)};
        const client = await open({stateDir: process.env.CLEANUP_STATE});
        try {
          const ref = JSON.parse(process.env.CLEANUP_REF);
          const run = await client.attach(ref);
          assert.deepEqual(run.ref, ref);
          const result = run.result('answer');
          const attemptId = JSON.parse(process.env.CLEANUP_ATTEMPT);
          async function requireStreaming() {
            if (attemptId === null) return;
            const observed = await result.deliveryAttempt(attemptId);
            assert.equal(observed.kind, 'found');
            assert.equal(observed.attempt.attempt_id, attemptId);
            assert.equal(observed.record.state, 'streaming');
            assert.equal(observed.hostReleaseReceipt, null);
          }
          const rows = (${enlargeRows.toString()})((${rowsFor.toString()})(500));
          await requireStreaming();
          assert.deepEqual(await result.all(), rows);
          await requireStreaming();
          console.log(rows.length);
        } finally { await client.close(); }
      `], {env: {...process.env, CLEANUP_STATE: stateDir,
        CLEANUP_REF: JSON.stringify(run.ref), CLEANUP_ATTEMPT: JSON.stringify(attemptId)},
      timeout: 15000});
      assert.equal(stdout.trim(), '500');
    };
    const reader = run.result('answer').rows();
    const cursor = reader[Symbol.asyncIterator]();
    assert.deepEqual(await cursor.next(), {done: false, value: rows[0]});
    // Keep backpressure on the first delivery until the independent process
    // confirms both its durable streaming state and the second full read.
    await readInAnotherProcess(reader.attemptId);
    assert.deepEqual(await cursor.next(), {done: false, value: rows[1]});
    const closing = client.close();
    assert.equal(client.close(), closing);
    await closing;
    client = undefined;
    await readInAnotherProcess(null);
    assert.deepEqual(starts, [run.ref]);
  } finally {
    await client?.close();
  }
  scratch.passed();
});
