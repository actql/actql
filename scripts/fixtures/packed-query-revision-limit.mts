import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import {connect, type RunReference} from '@actql/node';
import type {RunState, SubmissionReference} from '@actql/sdk';
import {withPackedAdoptedQueryHost} from './packed-adopted-source-free.mjs';
import {observeTwoSourceProvider} from './public-query-input.mjs';

type RevisionLimitCase = {
  mode: 'local' | 'remote';
  directory: string;
  database: string;
  realization: string;
};
type RetainedFailure = {
  pid: number;
  submissionRef: SubmissionReference;
  ref: RunReference;
  state: RunState;
};

// Separate Result producers require two compute selections after the Source
// acquisition. The one-revision policy must stop before the final Unit.
const revisionLimitProgram = {
  version: 'actql/0.1', id: 'query-revision-two-units',
  stages: [{
    id: 'producer',
    inputs: {records: {connector: 'crm/main', resource: 'r'}},
    steps: [{from: 'records', filter: {gte: [{field: 'amount'}, {literal: 20}]}, as: 'filtered'},
      {select: ['id'], as: 'producer_rows'}],
    results: {selected: {from: 'producer_rows', fields: ['id']}},
  }, {
    id: 'consumer',
    inputs: {prior: {result: {stage: 'producer', result: 'selected'}}},
    steps: [{from: 'prior', filter: {gte: [{field: 'id'}, {literal: 2}]}},
      {select: ['id'], as: 'ordered'}],
    results: {result: {from: 'ordered', fields: ['id']}},
  }, {
    id: 'finish',
    inputs: {prior: {result: {stage: 'consumer', result: 'result'}}},
    steps: [{from: 'prior', derive: {tag: {add: [{field: 'id'}, {literal: 1}]}}},
      {sort: [{field: 'id', dir: 'asc', nulls: 'last'}], as: 'ordered'}],
    results: {out: {from: 'ordered', fields: ['id', 'tag']}},
  }],
  results: {main: {from: {stage: 'finish', result: 'out'}}},
};

async function checkRevisionLimit({mode, directory, realization}: RevisionLimitCase,
    saved?: RetainedFailure): Promise<RetainedFailure> {
  if (saved !== undefined) assert.notEqual(process.pid, saved.pid);
  const starts: string[] = [];
  const observed = await withPackedAdoptedQueryHost<RetainedFailure>(mode, directory, realization, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
  }, async options => {
    const client = await connect(options);
    try {
      const submissionRef = saved?.submissionRef ?? client.newSubmission({nonce: 'packed-revision-limit-one'});
      const run = await client.run(revisionLimitProgram, {submissionRef});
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

async function checkAcquiredRevisionLimit(input: RevisionLimitCase, saved?: RetainedFailure) {
  const duckdb = createRequire(new URL('./node_modules/@actql/local-node/package.json', import.meta.url))(
    '@duckdb/node-api') as Parameters<typeof observeTwoSourceProvider>[0];
  const provider = observeTwoSourceProvider(duckdb, {source: input.database});
  try {
    const observed = await checkRevisionLimit(input, saved);
    const {sourceProviderOpens, sourceReadSessions} = provider.snapshot();
    assert.deepEqual(sourceProviderOpens, saved === undefined ? [input.database] : []);
    assert.equal(sourceReadSessions, saved === undefined ? 1 : 0);
    return observed;
  } finally {
    provider.restore();
  }
}

export async function exercisePackedQueryRevisionLimit(input: RevisionLimitCase) {
  const saved = await checkAcquiredRevisionLimit(input);
  execFileSync(process.execPath, [fileURLToPath(import.meta.url), '--replay-revision-limit'], {
    input: JSON.stringify({input, saved}), stdio: ['pipe', 'inherit', 'inherit'], timeout: 30_000,
  });
  console.log(`Packed query revision-limit refusal retained across processes (${input.mode})`);
}

if (process.argv[2] === '--replay-revision-limit') {
  const {input, saved} = JSON.parse(readFileSync(0, 'utf8')) as {input: RevisionLimitCase; saved: RetainedFailure};
  await checkAcquiredRevisionLimit(input, saved);
}
