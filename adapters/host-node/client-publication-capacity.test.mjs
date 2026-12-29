import {join} from 'node:path';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import test from 'node:test';
import assert from 'node:assert/strict';
import {open} from '../../packages/node/index.mjs';
import {tmpdir} from 'node:os';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';

test('public Local publishes and reopens all 100 aliases including distinct projections and empty rows', async () => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-publication-capacity-',
    label: 'Complete 100-Result Manifest and Saved delivery'});
  const stateDir = join(scratch.path, 'state');
  await adoptNativeLocalForTest({directory: stateDir});
  const results = Object.fromEntries(Array.from({length: 100}, (_, index) =>
    ['r' + index, {from: {stage: 'main', result: index % 2 ? 'y' : 'x'}}]));
  const names = Object.keys(results);
  const expectations = [], originals = [];
  const db = await open({stateDir});
  try {
    for (const count of [0, 1]) {
      const rows = Array.from({length: count}, () => ({x: 7, y: 9}));
      const expected = Object.fromEntries(names.map((name, index) => {
        const field = index % 2 ? 'y' : 'x';
        return [name, rows.map(row => ({[field]: row[field]}))];
      }));
      const program = {version: 'actql/0.1', id: 'publication-capacity-' + count,
        stages: [{id: 'main', inputs: {}, steps: [{as: 'v', values: {
          schema: {x: {type: 'number', nullable: false}, y: {type: 'number', nullable: false}}, rows,
        }}], results: {x: {from: 'v', fields: ['x']}, y: {from: 'v', fields: ['y']}}}], results};
      const run = await db.start(program);
      const state = await run.wait({signal: AbortSignal.timeout(60_000)});
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control.physical_stop, 'confirmed');
      assert.equal(state.result_available, true);
      assert.deepEqual(Object.keys(state.result_availability).sort(), names.toSorted());
      for (const name of names) assert.deepEqual(await run.result(name).all(), expected[name]);
      originals.push({ref: run.ref, runId: state.run_id, control: state.control});
      expectations.push(expected);
    }
  } finally {
    await db.close();
  }

  const clientEntry = new URL('../../packages/node/index.mjs', import.meta.url).href;
  const {stdout} = await promisify(execFile)(process.execPath, ['--input-type=module', '-e', `
    const [entry, stateDir, refs, names] = process.argv.slice(1);
    const {open} = await import(entry);
    const db = await open({stateDir});
    try {
      const originals = [], rows = [];
      for (const ref of JSON.parse(refs)) {
        const run = await db.attach(ref);
        const state = await run.status();
        const named = {};
        for (const name of JSON.parse(names)) named[name] = await run.result(name).all();
        originals.push({ref: run.ref, runId: state.run_id, control: state.control,
          status: state.status, available: state.result_available});
        rows.push(named);
      }
      console.log(JSON.stringify({pid: process.pid, originals, rows}));
    } finally {
      await db.close();
    }
  `, clientEntry, stateDir, JSON.stringify(originals.map(original => original.ref)),
  JSON.stringify(names)], {cwd: scratch.path, timeout: 120_000});
  const reopened = JSON.parse(stdout);
  assert.notEqual(reopened.pid, process.pid);
  assert.deepEqual(reopened.originals, originals.map(original => ({
    ...original, status: 'succeeded', available: true,
  })));
  assert.deepEqual(reopened.rows, expectations);
  scratch.passed();
});

test('normal Local close preserves accepted publication through immediate prewait and sibling paths', {timeout: 60000}, async t => {
  for (const mode of ['immediate', 'prewait', 'sibling']) {
    const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-close-' + mode + '-',
      label: 'Accepted Run graceful publication'});
    const stateDir = join(scratch.path, 'state');
    await adoptNativeLocalForTest({directory: stateDir});
    let first = await open({stateDir}), sibling, reopened;
    try {
      if (mode === 'sibling') sibling = await open({stateDir});
      const run = await first.startSource('SELECT 7 AS v', {format: 'sql'});
      if (mode === 'prewait') assert.equal((await run.wait()).status, 'succeeded');
      await first.close();
      await assert.rejects(first.startSource('SELECT 8 AS v', {format: 'sql'}));
      if (sibling !== undefined) {
        const original = await sibling.attach(run.ref);
        assert.equal((await original.wait()).status, 'succeeded');
        assert.deepEqual(await original.result('main').all(), [{v: 7}]);
        await sibling.close();
      }
      reopened = await open({stateDir});
      const original = await reopened.attach(run.ref);
      const state = await original.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(state.status, 'succeeded', mode);
      assert.equal(state.result_available, true, mode);
      const inspection = await original.inspect();
      assert.equal(inspection.run_state.legacy_state.control.cancellation_requested, false, mode);
      assert.deepEqual(await original.result('main').all(), [{v: 7}], mode);
      await reopened.close(); scratch.passed();
    } finally {await first.close(); await sibling?.close(); await reopened?.close();}
  }
});
