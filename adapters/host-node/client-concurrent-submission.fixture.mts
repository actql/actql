import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {connect} from '../../packages/node/index.mjs';
import type {Execution, RunReference, SubmissionReference} from '@actql/sdk';

type RetainedRun = {submission: SubmissionReference; ref: RunReference; state: Awaited<ReturnType<typeof readOriginal>>};
type ColdInput = {producerPid: number; retained: RetainedRun[]};
type Adopt = (directory: string, policy: {resultNames: string[]}) => Promise<unknown>;

const rows = Array.from({length: 1000}, (_, x) => ({x}));
const program = {
  version: 'actql/0.1', id: 'concurrent-values-submission', stages: [{
    id: 'main', inputs: {},
    steps: [{as: 'source', values: {schema: {x: {type: 'number', nullable: false}}, rows}}],
    results: {rows: {from: 'source', fields: ['x']}},
  }],
  results: {answer: {from: {stage: 'main', result: 'rows'}}},
};

async function openOriginal(module: string, directory: string, starts: RunReference[]) {
  const clientModule: {connect: typeof connect} = await import(module);
  const {connect: open} = clientModule;
  return open({
    mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {observe(event, {ref}) {
      if (event === 'physical_start_reserved') starts.push(ref);
    }}},
  });
}

async function readOriginal(run: Execution, signal: AbortSignal) {
  const state = await run.wait({until: 'terminal', signal});
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control?.physical_stop, 'confirmed');
  const result = run.result('answer');
  assert.deepEqual(await result.all({signal}), rows);
  const {resultArtifactCid} = await result.describe({signal});
  assert.match(resultArtifactCid, /^sha256:[0-9a-f]{64}$/);
  return {runId: state.run_id, revision: state.revision, control: state.control, resultArtifactCid};
}

export function registerLocalConcurrentSubmission(clientModule: string, adopt: Adopt) {
  test('durable Local concurrent submissions share the same ref and retain an independent ref', async () => {
    const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-concurrent-submission-'));
    const directory = join(scratch, 'host');
    const savedPath = join(scratch, 'runs.json');
    const starts: RunReference[] = [];
    await adopt(directory, {resultNames: ['answer']});
    const client = await openOriginal(clientModule, directory, starts);
    const signal = AbortSignal.timeout(30_000);
    try {
      const original = client.newSubmission({nonce: 'concurrent-original'});
      const independent = client.newSubmission({nonce: 'concurrent-independent'});
      const outcomes = await Promise.allSettled([
        client.start(program, {submissionRef: original, attemptId: 'original', signal}),
        client.start(program, {submissionRef: original, attemptId: 'duplicate', signal}),
        client.start(program, {submissionRef: independent, attemptId: 'independent', signal}),
      ]);
      const [first, duplicate, other] = outcomes.map(outcome => {
        if (outcome.status === 'rejected') throw outcome.reason;
        return outcome.value;
      });
      assert(first && duplicate && other);
      assert.deepEqual(duplicate.ref, first.ref);
      assert.notDeepEqual(other.ref, first.ref);
      const retained = [
        {submission: original, ref: first.ref, state: await readOriginal(first, signal)},
        {submission: independent, ref: other.ref, state: await readOriginal(other, signal)},
      ];
      assert.deepEqual(starts.map(ref => ref.runDefinitionCid).sort(),
        retained.map(({ref}) => ref.runDefinitionCid).sort());
      await writeFile(savedPath, JSON.stringify({producerPid: process.pid, retained}), {flag: 'wx'});
    } finally {
      await client.close();
    }
    const {stdout} = await promisify(execFile)(process.execPath, [
      fileURLToPath(import.meta.url), '--reopen-concurrent-submissions', clientModule, directory, savedPath,
    ], {timeout: 120_000});
    const reopened = JSON.parse(stdout) as {pid: number; runs: number};
    assert.notEqual(reopened.pid, process.pid);
    assert.equal(reopened.runs, 2);
    await rm(scratch, {recursive: true, force: true});
  });
}

if (process.argv[2] === '--reopen-concurrent-submissions') {
  const [clientModule, directory, savedPath] = process.argv.slice(3);
  assert(clientModule && directory && savedPath);
  const {producerPid, retained} = JSON.parse(await readFile(savedPath, 'utf8')) as ColdInput;
  assert.notEqual(process.pid, producerPid);
  const starts: RunReference[] = [];
  const client = await openOriginal(clientModule, directory, starts);
  const signal = AbortSignal.timeout(30_000);
  try {
    for (const {submission, ref, state} of retained) {
      const original = await client.lookupSubmission(submission, {signal});
      assert.equal(original.kind, 'ready');
      assert.deepEqual(original.submissionRef, submission);
      assert.deepEqual(original.admission.ref, ref);
      const run = await client.attach(ref, {signal});
      assert.deepEqual(run.ref, ref);
      assert.deepEqual(await readOriginal(run, signal), state);
    }
    assert.deepEqual(starts, []);
  } finally {
    await client.close();
  }
  console.log(JSON.stringify({pid: process.pid, runs: retained.length}));
}
