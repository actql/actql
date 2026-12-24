import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {sealedResultCases, sealedResultProgram, verifySealedResultIdentity, verifySealedResultRows} from './sealed-result-replay.mjs';

const [phase, scenario, clientModule] = process.argv.slice(2);
assert(scenario === undefined || scenario === 'equal-outputs');
const {connect}: typeof import('@actql/node') = await import(clientModule ?? '@actql/node');
const count = scenario === 'equal-outputs' ? 2 : 1;
const entry = scenario === 'equal-outputs'
  ? {id: 'equal-outputs', leftRows: 2, rightRows: 1, columns: 2, sorted: false}
  : sealedResultCases.find(entry => entry.id === '100k-15');
assert(entry);
const directory = resolve('sealed-result-state');
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
try {
  if (phase === 'save') {
    const text = JSON.stringify(sealedResultProgram(entry));
    const runs = await Promise.all(Array.from({length: count},
      () => client.startSource(text, {format: 'json'})));
    const states = await Promise.all(runs.map(run => run.wait({signal: AbortSignal.timeout(120000)})));
    for (const state of states) {
      console.log(JSON.stringify(state));
      assert.equal(state.status, 'succeeded', JSON.stringify(state.terminal_error));
    }
    const refs = runs.map(run => run.ref);
    assert.equal(new Set(refs.map(ref => ref.runDefinitionCid)).size, count);
    await writeFile('sealed-run.json', JSON.stringify({refs, savePid: process.pid}));
  } else {
    assert.equal(phase, 'cold');
    const {refs, savePid} = JSON.parse(await readFile('sealed-run.json', 'utf8'));
    assert.notEqual(process.pid, savePid);
    assert.equal(refs.length, count);
    for (const ref of refs) {
      const run = await client.attach(ref);
      assert.deepEqual(run.ref, ref);
      await verifySealedResultRows(entry, run.result('answer').rows());
      const definition = count === 1 ? undefined : ref.runDefinitionCid;
      console.log(JSON.stringify(await verifySealedResultIdentity(entry, directory, definition)));
    }
  }
} finally {await client.close();}
