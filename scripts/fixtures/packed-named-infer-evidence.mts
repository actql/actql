import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect, type InferEvidenceCaptureScope} from '@actql/node';
const phase = process.argv[2];
assert(phase === 'named' || phase === 'cold-named');
const signal = AbortSignal.timeout(30_000);

const scopes: InferEvidenceCaptureScope[] = [];
const captures: Readonly<Record<string, unknown>>[] = [];
const receipts: Readonly<Record<string, unknown>>[] = [];
const client = await connect({mode: 'local', profile: 'mock', installation: {inferEvidence: {
  target: ['captured', 'unused'], kind: 'typed-input', destination: 'local:evaluator', maxBytes: 65536,
  async authorizeCapture(scope) {
    scopes.push(scope);
    return scope.target === 'captured' && scope.calls.length === 1;
  },
  sink: {
    async capture(original) { captures.push(original); return {status: 'complete'}; },
    async record(receipt) { receipts.push(receipt); },
  },
}}});

async function namedEvidence() {
  const run = await client.start({
    version: 'actql/0.1', id: 'named-infer', stages: [{id: 'main', inputs: {}, steps: [
      {values: {schema: {id: {type: 'string', nullable: false}, notes: {type: 'string', nullable: false},
        active_users: {type: 'int64', nullable: false}, trend: {type: 'string', nullable: false}},
      rows: [{id: '001Acme', notes: 'falling usage', active_users: '4', trend: 'down'}]}, as: 'input'},
      {assert_rows: {unique_by: ['id']}, as: 'unique'},
      {infer: {contract: 'model-task:churn-risk.v1', key: 'id', input: {notes: {field: 'notes'},
        active_users: {field: 'active_users'}, trend: {field: 'trend'}}}, as: 'captured'},
      {select: ['outcome'], as: 'answer'},
    ], results: {answer: {from: 'answer', fields: ['outcome']}}}],
    results: {answer: {from: {stage: 'main', result: 'answer'}}},
  });
  const state = await run.wait({signal});
  assert.equal(state.status, 'succeeded');
  assert.equal(scopes.length, 1);
  assert.equal(captures.length, 1);
  assert.equal(receipts.length, 1);
  const scope = scopes[0]!;
  assert.equal(scope.runId, state.run_id);
  assert.equal(scope.subject.runDefinitionCid, run.ref.runDefinitionCid);
  assert.equal(scope.subject.authorityScopeCid, run.ref.authorityScopeCid);
  const capture = captures[0]!;
  assert.equal(capture.attemptCid, scope.calls[0]!.attemptCid);
  assert.deepEqual(capture.subject, scope.subject);
  assert.deepEqual(capture.policy, scope.policy);
  const wires = capture.wires as {typedInput: string};
  assert.deepEqual(Object.keys(wires), ['typedInput']);
  const input = JSON.parse(wires.typedInput);
  assert.equal(input.model_call_slot_cid, scope.calls[0]!.modelCallSlotCid);
  assert.equal(input.inputs.notes, 'falling usage');
  const manifest = receipts[0]!.manifest as {status: string; subject: unknown};
  assert.equal(manifest.status, 'complete');
  assert.deepEqual(manifest.subject, scope.subject);
  await writeFile('named-evidence.json', JSON.stringify({ref: run.ref, pid: process.pid, manifest, wires}),
    {flag: 'wx', mode: 0o600});
}

try {
  if (phase === 'named') {
    await namedEvidence();
  } else {
    const saved = JSON.parse(await readFile('named-evidence.json', 'utf8'));
    assert.notEqual(saved.pid, process.pid);
    const named = await client.attach(saved.ref);
    assert.equal((await named.wait({signal})).status, 'succeeded');
    assert.equal(saved.manifest.subject.runDefinitionCid, named.ref.runDefinitionCid);
    assert.equal(JSON.parse(saved.wires.typedInput).inputs.notes, 'falling usage');
    assert.equal(scopes.length + captures.length + receipts.length, 0);
  }
} finally {
  await client.close();
}
console.log(JSON.stringify({fixture: 'named-infer-evidence', phase, pid: process.pid}));
