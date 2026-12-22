import assert from 'node:assert/strict';
import {readFile, stat, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import type {RunReference} from '@actql/sdk';
import {assertLargeDefaultResult, largeDefaultResultProgram} from './large-default-result.mjs';

const phase = process.argv[2];
assert(phase === 'fresh' || phase === 'cold');
const savedFile = 'large-result-run.json';
const signal = AbortSignal.timeout(30_000);
if (phase === 'fresh') await assert.rejects(stat('.actql'), {code: 'ENOENT'});
const client = await connect({mode: 'local', profile: 'mock'});
try {
  let run;
  if (phase === 'fresh') {
    run = await client.startSource(JSON.stringify(largeDefaultResultProgram), {format: 'json'});
    const state = await run.wait({signal});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
  } else {
    const saved: {ref: RunReference; pid: number} = JSON.parse(await readFile(savedFile, 'utf8'));
    assert.notEqual(process.pid, saved.pid);
    run = await client.attach(saved.ref);
    assert.deepEqual(run.ref, saved.ref);
    assert.equal((await run.status()).status, 'succeeded');
  }
  const result = assertLargeDefaultResult(await run.result('main').all({signal}));
  if (phase === 'fresh') {
    await writeFile(savedFile, JSON.stringify({ref: run.ref, pid: process.pid}), {flag: 'wx'});
  }
  console.log(JSON.stringify({fixture: 'mock-large-default-result', phase, ref: run.ref, ...result}));
} finally {
  await client.close();
}
