import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {open} from '../../packages/node/index.mjs';
import {createHostObservationConnection} from '@actql/local-node/observation';

test('installed Journal counts selected rows once per unchanged Run state and never for refused status', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-selected-rows-'));
  const records = [];
  const observation = createHostObservationConnection({include: ['run'], correlation: {include: ['run']},
    events: {level: 'diagnostic'}, measurements: {include: ['rows']}, deliver: record => records.push(record)});
  let host;
  t.after(async () => {
    await host?.close();
    await rm(directory, {recursive: true, force: true});
  });
  host = await open({stateDir: directory, installation: {observation}});
  const targets = [];
  for (const id of [1, 2, 3]) {
    const run = await host.startSource(`SELECT ${id} AS id`, {format: 'sql'});
    const complete = await run.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(complete.status, 'succeeded');
    targets.push({run, complete});
  }
  const selected = targets[0];
  const reread = await (await host.attach(selected.run.ref)).status();
  assert.equal(reread.run_id, selected.complete.run_id);
  assert.equal(reread.status, 'succeeded');
  assert.equal(reread.control.revision, selected.complete.control.revision);
  const foreign = {...selected.run.ref, runDefinitionCid: 'sha256:' + 'f'.repeat(64)};
  await assert.rejects(host.attach(foreign), {code: 'RunStateAccessDenied'});
  await host.close();
  const rows = records.filter(record => record.event === 'selected_rows_observed');
  const expected = targets.map(({run}) => run.ref.runDefinitionCid).sort();
  assert.deepEqual(rows.map(row => row.attributes['actql.run.definition_cid']).sort(), expected);
  for (const {attributes} of rows) {
    assert.equal(attributes['actql.rows.returned'], 1);
    assert.equal(attributes['actql.rows.selection'], 'run-definition');
    assert.equal(attributes['actql.rows.coverage'], 'selected-returned');
  }
});
