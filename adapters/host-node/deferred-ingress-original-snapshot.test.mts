import assert from 'node:assert/strict';
import test from 'node:test';
import {explainSubmission, getSubmissionInput} from '../../packages/sdk/index.mjs';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
import {submissionEpoch, originalSubmission, readySubmissionAttempt} from '../../packages/sdk/submission-fixture.mjs';

const ref = {namespaceId: 'original', authorityScopeCid: submissionEpoch.authorityScopeCid,
  runDefinitionCid: 'sha256:' + 'd'.repeat(64)};
const profile = {submissionEpoch, version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'durable', scopeRef: 'actor', capabilities: ['aql-document'],
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 2048}};
const connection = {mode: 'local', owner: 'local', durability: 'durable'} as const;

test('an attach delayed by the Host keeps the original Run reference', async t => {
  const release = Promise.withResolvers<void>();
  const client = await connectInProcess(connection, {async perform(operation, body) {
    if (operation === 'connect') return profile;
    assert.equal(operation, 'attach');
    await release.promise;
    assert.ok('ref' in body);
    assert.deepEqual(body.ref, ref);
    return {ref: body.ref, revision: 0, durability: 'durable'};
  }});
  t.after(() => client.close());
  const requested = {...ref};
  const pending = client.attach(requested);
  requested.runDefinitionCid = 'sha256:' + 'e'.repeat(64);
  requested.namespaceId = 'replacement';
  release.resolve();
  const actual = await pending;
  assert.deepEqual(actual.ref, ref);
  assert.notStrictEqual(actual.ref, requested);
  assert.ok(Object.isFrozen(actual.ref));
});

test('deferred Source submission keeps its original bindings and observes a later denial', async t => {
  let allowed = true, checks = 0, starts = 0;
  const release = Promise.withResolvers<void>();
  const client = await connectInProcess(connection, {async perform(operation, body) {
    if (operation === 'connect') return profile;
    assert.equal(operation, 'submit-intent');
    await release.promise;
    checks++;
    assert.ok('attemptRef' in body);
    if (!allowed) return {kind: 'refused', reason: 'authorization',
      attemptRef: body.attemptRef, guarantee: 'attempt_uncommitted_unconsumed'};
    assert.ok('parameters' in body);
    assert.deepEqual(body.parameters, {n: {value: 1}});
    starts++;
    return readySubmissionAttempt(body, {ref, revision: 0, durability: 'durable'});
  }});
  t.after(() => client.close());
  const parameters = {n: {value: 1}};
  const submit = (id: string) => client.startSource('SELECT :n AS n', {parameters,
    format: 'sql', submissionRef: originalSubmission(id), attemptId: id});
  const pending = submit('original-attempt');
  const captured = getSubmissionInput(pending);
  parameters.n.value = 99;
  release.resolve();
  assert.ok(captured);
  assert.strictEqual(getSubmissionInput(await pending), captured);
  assert.deepEqual(captured.parameters, {n: {value: 1}});
  allowed = false;
  await assert.rejects(submit('revoked-attempt'), error => {
    const denial = explainSubmission(error);
    assert.ok(denial?.observation === 'refused');
    assert.equal(denial.attemptRef.attemptId, 'revoked-attempt');
    return true;
  });
  assert.equal(checks, 2);
  assert.equal(starts, 1);
});
