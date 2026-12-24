import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import type {RunReference} from '@actql/sdk';

const [directory, observations] = process.argv.slice(2);
assert(directory && observations);
const originals = JSON.parse(await readFile(observations, 'utf8')) as
  {ref: RunReference; readRows: boolean}[];
const runs = [];
{
  await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
  for (const original of originals) {
    const run = await client.attach(original.ref);
    const state = await run.status();
    runs.push({ref: run.ref, state, ...(original.readRows ? {rows: await run.result('rows').all()} : {})});
  }
}
process.stdout.write(JSON.stringify({pid: process.pid, runs}));
