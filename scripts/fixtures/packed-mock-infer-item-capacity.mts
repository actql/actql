import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import type {RunReference} from '@actql/sdk';
import {assertMockInferItemRows, mockInferItemCases, mockInferItemJournal, prepareMockInferItemCase}
  from './mock-infer-item-capacity.mjs';

const [, , phase, name] = process.argv;
const testCase = mockInferItemCases.find(item => item.name === name);
assert(testCase && (phase === 'fresh' || phase === 'cold'));
const expectedStatus = testCase.sent > 0 ? 'succeeded' : 'failed';
const input = phase === 'fresh' ? await prepareMockInferItemCase('.', testCase) : undefined;
const client = await connect({mode: 'local', profile: 'mock'});
const marker = 'mock-items-run.json';
try {
  if (input !== undefined) {
    const submitted = await client.run(input.text, {
      format: input.format, submissionRef: client.newSubmission({nonce: testCase.name}),
    });
    const state = await submitted.wait({signal: AbortSignal.timeout(60_000)});
    assert.equal(state.status, expectedStatus, JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    const snapshot = mockInferItemJournal('.');
    assert.equal(snapshot.runs, 1);
    assert.equal(snapshot.entries, testCase.sent);
    assert.equal(snapshot.settlements, testCase.sent);
    if (testCase.sent > 0) {
      assertMockInferItemRows(
        await submitted.result('updates').all({signal: AbortSignal.timeout(30_000)}), testCase.sent,
      );
      assert.deepEqual(mockInferItemJournal('.'), snapshot);
    } else {
      assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
      assert.equal(state.result_available, false);
      assert.equal(snapshot.publications, 0);
    }
    await writeFile(marker, JSON.stringify({ref: submitted.ref, pid: process.pid,
      runId: state.run_id, failure: state.terminal_error, snapshot}), {flag: 'wx'});
  } else {
    const saved: {ref: RunReference; pid: number; runId: string; failure?: unknown;
      snapshot: ReturnType<typeof mockInferItemJournal>} = JSON.parse(await readFile(marker, 'utf8'));
    assert.notEqual(process.pid, saved.pid);
    const run = await client.attach(saved.ref);
    assert.deepEqual(run.ref, saved.ref);
    const state = await run.status();
    assert.equal(state.run_id, saved.runId);
    assert.equal(state.status, expectedStatus);
    assert.equal(state.control?.physical_stop, 'confirmed');
    if (testCase.sent > 0) {
      assertMockInferItemRows(await run.result('updates').all({signal: AbortSignal.timeout(30_000)}), testCase.sent);
    } else {
      assert.deepEqual(state.terminal_error, saved.failure);
      await assert.rejects(run.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    assert.deepEqual(mockInferItemJournal('.'), saved.snapshot);
  }
} finally { await client.close(); }
console.log(JSON.stringify({fixture: 'mock-infer-item-capacity', name, phase, pid: process.pid}));
