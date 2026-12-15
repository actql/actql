import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {connect} from '@actql/node';
import {sealedResultCases, sealedResultProgram, verifySealedResultIdentity, verifySealedResultRows} from './sealed-result-replay.mjs';

const entry = sealedResultCases.find(entry => entry.id === '100k-15');
assert(entry);
const directory = resolve('sealed-result-state');
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
try {
  if (process.argv[2] === 'save') {
    const run = await client.startSource(JSON.stringify(sealedResultProgram(entry)), {format: 'json'});
    const state = await run.wait({signal: AbortSignal.timeout(120000)});
    console.log(JSON.stringify(state));
    assert.equal(state.status, 'succeeded', JSON.stringify(state.terminal_error));
    await writeFile('sealed-run.json', JSON.stringify({ref: run.ref, savePid: process.pid}));
  } else {
    assert.equal(process.argv[2], 'cold');
    const {ref, savePid} = JSON.parse(await readFile('sealed-run.json', 'utf8'));
    assert.notEqual(process.pid, savePid);
    const run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    await verifySealedResultRows(entry, run.result('answer').rows());
    console.log(JSON.stringify(await verifySealedResultIdentity(entry, directory)));
  }
} finally {await client.close();}
