import assert from 'node:assert/strict';
import {readFile, rename, stat, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import type {Client, Execution, RunReference} from '@actql/sdk';

type SavedRun = {ref: RunReference; pid: number};

const phase = process.argv[2];
assert(phase === 'fresh' || phase === 'cold' || phase === 'edited' || phase === 'cold-edited');
assert.deepEqual(process.execArgv, []);
assert.equal(process.env.NODE_OPTIONS, undefined);
const originalReason = 'falling usage and a competitor evaluation';
const editedReason = 'cancelled a renewal after a new competitor evaluation';
const originalRun = 'original-infer-run.json';
const editedRun = 'edited-infer-run.json';
const answer = 'mock/churn-risk.v1.answers.yaml';
const signal = AbortSignal.timeout(30_000);

async function checkResult(run: Execution, reason: string) {
  const rows = await run.result('updates').all({signal});
  rows.sort((a, b) => String(a.id).localeCompare(String(b.id)));
  assert.deepEqual(rows.map(({id, risk}) => ({id, risk})), [
    {id: '001Acme', risk: {input_key: {id: '001Acme'}, outcome: 'ok',
      value: {level: 'high', reason}}},
    {id: '001Globex', risk: {input_key: {id: '001Globex'}, outcome: 'ok',
      value: {level: 'high', reason: 'support tickets about pricing'}}},
  ]);
}

async function coldResult(client: Client, path: string, reason: string) {
  const saved: SavedRun = JSON.parse(await readFile(path, 'utf8'));
  assert.notEqual(process.pid, saved.pid);
  const run = await client.attach(saved.ref);
  assert.deepEqual(run.ref, saved.ref);
  await checkResult(run, reason);
  return run.ref;
}

async function submit(client: Client, path: string, reason: string, previous?: RunReference) {
  const template = await readFile('churn-risk.aql', 'utf8');
  const effect = template.indexOf('\n|> EFFECT UPDATE ');
  assert(effect > 0);
  // The template's Sources, join and INFER produce the input to its Effect.
  const source = template.slice(0, effect).trimEnd() + ';';
  const check = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'aql'});
  assert(check.outcome === 'completed', JSON.stringify(check));
  assert.equal(check.report.runnable.verdict, 'yes', JSON.stringify(check.report));
  const run = await client.startSource(source, {format: 'aql'});
  if (previous !== undefined) assert.notDeepEqual(run.ref, previous);
  const state = await run.wait({signal});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  await checkResult(run, reason);
  await writeFile(path, JSON.stringify({ref: run.ref, pid: process.pid}), {flag: 'wx'});
  return run.ref;
}

if (phase === 'fresh') await assert.rejects(stat('.actql'), {code: 'ENOENT'});
const client = await connect({mode: 'local', profile: 'mock'});
let ref: RunReference;
try {
  assert((await stat('.actql')).isDirectory());
  switch (phase) {
    case 'fresh': ref = await submit(client, originalRun, originalReason); break;
    case 'cold': ref = await coldResult(client, originalRun, originalReason); break;
    case 'edited': {
      const previous = await coldResult(client, originalRun, originalReason);
      ref = await submit(client, editedRun, editedReason, previous);
      break;
    }
    case 'cold-edited': ref = await coldResult(client, editedRun, editedReason); break;
  }
} finally {
  await client.close();
}
if (phase === 'cold') {
  const before = await stat(answer);
  const text = await readFile(answer, 'utf8');
  assert(text.includes(originalReason));
  await writeFile(answer + '.stage', text.replace(originalReason, editedReason), {flag: 'wx', mode: 0o600});
  await rename(answer + '.stage', answer);
  const after = await stat(answer);
  assert.notEqual(before.ino, after.ino);
  assert.notEqual(before.size, after.size);
}
console.log(JSON.stringify({fixture: 'churn-risk-mock', phase, pid: process.pid, ref}));
