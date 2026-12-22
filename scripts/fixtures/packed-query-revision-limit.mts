import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {connect, type RunReference} from '@actql/node';
import type {RunState, SubmissionReference} from '@actql/sdk';
import {withPackedAdoptedQueryHost} from './packed-adopted-source-free.mjs';

type RevisionLimitCase = {
  mode: 'local' | 'remote';
  directory: string;
  realization: string;
  text: string;
};
type RetainedFailure = {
  pid: number;
  submissionRef: SubmissionReference;
  ref: RunReference;
  state: RunState;
};

async function checkRevisionLimit({mode, directory, realization, text}: RevisionLimitCase,
    saved?: RetainedFailure): Promise<RetainedFailure> {
  if (saved !== undefined) assert.notEqual(process.pid, saved.pid);
  const starts: string[] = [];
  const observed = await withPackedAdoptedQueryHost<RetainedFailure>(mode, directory, realization, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
  }, async options => {
    const client = await connect(options);
    try {
      const submissionRef = saved?.submissionRef ?? client.newSubmission({nonce: 'packed-revision-limit-four'});
      const run = await client.startSource(text, {format: 'sql', submissionRef});
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual(lookup.admission.ref, run.ref);

      const original = await client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const state = await original.status();
      assert.equal(state.status, 'failed');
      assert.ok(state.terminal_error);
      assert.equal(state.terminal_error.code, 'ACTQL_E_EXECUTION_LIMIT');
      assert.match(state.terminal_error.message, /revision count limit/u);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      await assert.rejects(original.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual(await original.reconcile(), state);
      if (saved !== undefined) {
        assert.deepEqual(run.ref, saved.ref);
        assert.deepEqual(state, saved.state);
      }
      return {pid: process.pid, submissionRef, ref: run.ref, state};
    } finally {
      await client.close();
    }
  });
  assert.deepEqual(starts, saved === undefined ? [observed.ref.runDefinitionCid] : []);
  return observed;
}

export async function exercisePackedQueryRevisionLimit(input: RevisionLimitCase) {
  const saved = await checkRevisionLimit(input);
  execFileSync(process.execPath, [fileURLToPath(import.meta.url), '--replay-revision-limit'], {
    input: JSON.stringify({input, saved}), stdio: ['pipe', 'inherit', 'inherit'], timeout: 30_000,
  });
  console.log(`Packed query four-revision refusal retained across processes (${input.mode})`);
}

if (process.argv[2] === '--replay-revision-limit') {
  const {input, saved} = JSON.parse(readFileSync(0, 'utf8')) as {input: RevisionLimitCase; saved: RetainedFailure};
  await checkRevisionLimit(input, saved);
}
