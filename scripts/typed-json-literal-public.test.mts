import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import type {LocalRunObserver} from '@actql/local-node';
import {connect} from '@actql/node';
import {typedJsonLiteralSuccesses} from './fixtures/typed-json-literal-input.mjs';

test('typed JSON capture survives Store commit and fresh-process Host restart', async () => {
  const directory = fileURLToPath(new URL('./typed-json-adopted', import.meta.url));
  // A fresh process performs execution, Captured Run publication and durable
  // Store commit. The reader cannot reuse its in-memory Result or Value owner.
  const child = `
    import assert from 'node:assert/strict';
    import {readFileSync, realpathSync, writeFileSync} from 'node:fs';
    import {join} from 'node:path';
    import {mock} from 'node:test';
    import {connect} from ${JSON.stringify(import.meta.resolve('@actql/node'))};
    import {observeGraphSnapshotFiles} from ${JSON.stringify(new URL('./fixtures/graph-snapshot-observation.mjs', import.meta.url).href)};
    const {directory, inputs} = JSON.parse(readFileSync(0, 'utf8'));
    const snapshots = observeGraphSnapshotFiles(mock, realpathSync(join(directory, 'results')),
      join(directory, 'state', 'client.sqlite3'));
    const starts = [];
    const client = await connect({mode: 'local', owner: 'local', installation: {directory,
      authorization: {observe(name, detail) {
        if (name === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
      }}}});
    const records = [];
    try {
      for (const input of inputs) {
        const submissionRef = client.newSubmission({nonce: input.name});
        const record = {submissionRef};
        records.push(record);
        writeFileSync(join(directory, 'original-submissions.json'), JSON.stringify(records));
        const run = await client.startSource(input.text, {format: input.format, submissionRef});
        const state = await run.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(state.status, 'succeeded',
          JSON.stringify({name: input.name, state}));
        const result = run.result('answer');
        assert.deepEqual(await result.all(), input.expected);
        if (input.graphSnapshots) {
          const graphs = snapshots().filter(item => item.rowCount === undefined &&
            item.original?.run === run.ref.runDefinitionCid);
          assert.deepEqual(graphs.map(snapshot => snapshot.cid), input.graphSnapshots);
          for (const snapshot of graphs) {
            assert.equal(snapshot.reclaimed, true);
            assert.ok(snapshot.bytes > 0);
            assert.equal(snapshot.verifiedReadBytes, snapshot.bytes);
          }
        }
        Object.assign(record, {ref: run.ref, description: await result.describe()});
        writeFileSync(join(directory, 'original-submissions.json'), JSON.stringify(records));
      }
      assert.deepEqual(starts, records.map(record => record.ref.runDefinitionCid));
    } finally {
      try { await client.close(); } finally { snapshots.close(); }
    }
    process.stdout.write(JSON.stringify(records));
  `;
  const records = JSON.parse(execFileSync(process.execPath,
    ['--input-type=module', '-e', child], {encoding: 'utf8', timeout: 60_000,
      input: JSON.stringify({directory, inputs: typedJsonLiteralSuccesses})}));
  const starts: string[] = [];
  const observe: LocalRunObserver = (name, detail) => {
    if (name === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
  };
  const client = await connect({mode: 'local', owner: 'local',
    installation: {directory, authorization: {observe}}});
  try {
    for (const [index, input] of typedJsonLiteralSuccesses.entries()) {
      const execution = await client.attach(records[index].ref);
      const state = await execution.wait({signal: AbortSignal.timeout(30_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify({directory, state}));
      assert.deepEqual(await execution.result('answer').all(), input.expected);
      assert.deepEqual((await execution.result('answer').describe()).columns, input.columns);
      assert.deepEqual(await execution.result('answer').describe(),
        records[index].description);
      assert.deepEqual(execution.ref, records[index].ref);
      // Reusing the original request must recover the same durable Run.
      const repeated = await client.startSource(input.text, {format: input.format,
        submissionRef: records[index].submissionRef});
      assert.deepEqual(repeated.ref, execution.ref);
      assert.deepEqual(await repeated.result('answer').all(), input.expected);
    }
    assert.deepEqual(starts, []);
  } finally { await client.close(); }
});
