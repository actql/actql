import assert from 'node:assert/strict';
import test, {mock} from 'node:test';
import {connect, connectInProcess, getSubmissionInput} from './index.mjs';
import {readySubmissionAttempt, submissionEpoch} from './submission-fixture.mjs';
import {computationPlan} from '../../scripts/fixtures/effectful-static-plan-vectors.mjs';
import type {WireClientBodyByOperation} from '@actql/client-wire';

test('Client.run takes explicit text or a Program through the same submit operation', async t => {
  const ref = {namespaceId: 'published-run', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${'b'.repeat(64)}`};
  const profile = {submissionEpoch, version: 'actql-client-host/0.1', mode: 'remote',
    owner: 'remote', durability: 'durable', scopeRef: 'original', capabilities: [],
    limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
      maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
  const submitted: (WireClientBodyByOperation['submit-intent'] & {stopBefore?: string})[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: {body: string}) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile);
    assert.equal(operation, 'submit-intent', 'run does not wait or read a Result');
    const body = JSON.parse(init.body);
    submitted.push(body);
    return Response.json(readySubmissionAttempt(body, {ref, durability: 'durable', revision: 1}));
  });
  t.after(() => mock.restoreAll());
  const client = await connect({mode: 'remote', endpoint: 'https://host.example/', token: 'token'});
  t.after(() => client.close());
  const textOptions = {format: 'sql', submissionRef: client.newSubmission({nonce: 'text'}),
    parameters: {n: 1}, stopBefore: 'commit'} as const;
  const program = {version: 'actql/0.1', id: 'example', stages: []};
  const text = await client.run('SELECT @n AS n', textOptions);
  const structured = await client.run(program, {submissionRef: client.newSubmission({nonce: 'program'})});
  const replay = await client.run('SELECT @n AS n', textOptions);
  assert.deepEqual([text.ref, structured.ref, replay.ref], [ref, ref, ref]);
  assert.deepEqual(submitted.map(body => [body.kind, body.input]), [
    ['aql', {text: 'SELECT @n AS n', format: 'sql'}], ['program', program],
    ['aql', {text: 'SELECT @n AS n', format: 'sql'}],
  ]);
  assert.equal(submitted[0].intentCid, submitted[2].intentCid);
  assert.notEqual(submitted[0].intentCid, submitted[1].intentCid);
  assert.deepEqual(submitted[0].parameters, {n: 1});
  assert.equal(submitted[0].stopBefore, 'commit');
  assert.deepEqual(getSubmissionInput(replay)?.submissionRef, textOptions.submissionRef);
  assert.equal(Object.hasOwn(client, 'start'), false);
  assert.equal(Object.hasOwn(client, 'startSource'), false);
  assert.equal(Object.hasOwn(client, 'plan'), false);
  const noFormat = Reflect.apply(client.run, client, ['SELECT 1 AS n']);
  await assert.rejects(noFormat, {code: 'InvalidAqlDocument'});
  assert.equal(submitted.length, 3);
});

test('Execution.explain returns the same saved Plan and attempt in one read when Facts are refused', async t => {
  const ref = {namespaceId: 'published-run', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${'b'.repeat(64)}`};
  const profile = {version: 'actql-client-host/0.1', mode: 'local',
    owner: 'local', durability: 'durable', scopeRef: 'original', capabilities: [],
    limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
      maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
  const calls: string[] = [];
  const reply = {version: 'actql-run-explanation-view/0.1', run_ref: ref, plan_view: computationPlan,
    explanation: {state: 'refused', code: 'RunExplanationEncodingRejected'},
    execution_attempts: [{task: 0, attempt: 1, strategy_revision: 0, site: 'local',
      logical_step_ids: [computationPlan.logical_map.steps[0].step_id], candidates: [], quantities: []}]};
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {async perform(operation) {
    calls.push(operation);
    if (operation === 'connect') return profile;
    if (operation === 'attach') return {ref, durability: 'durable', revision: 1};
    assert.equal(operation, 'run-explanation');
    return reply;
  }});
  t.after(() => client.close());
  const execution = await client.attach(ref);
  assert.equal(Object.hasOwn(execution, 'plan'), false);
  assert.deepEqual(await execution.explain(), reply);
  assert.deepEqual(calls, ['connect', 'attach', 'run-explanation']);
});
