import test from 'node:test';
import assert from 'node:assert/strict';
import './loopback-http.test.mjs';
import {clientHostOperations, clientWorkspaceMatches, prepareClientHostRequest, validClientBody}
  from '../../packages/client-wire/index.mjs';
import {workspaceHttpRequests} from './fixtures/workspace-http-requests.fixture.mjs';

const ref = {namespaceId: 'separate-namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const connection = {mode: 'remote', owner: 'remote', consentRefs: [], runners: [],
  workspaceId: 'workspace-A'};
const submissionRef = {epoch: {version: 'actql-submission-epoch/0.1',
  authorityScopeCid: ref.authorityScopeCid, epochNonce: 'd'.repeat(64),
  authenticator: 'e'.repeat(64), notBefore: 1_800_000_000_000,
  expiresAt: 1_800_000_001_000}, nonce: 'saved-submission'};
const nodeOperations = clientHostOperations.filter(operation => operation !== 'submit');
// Independent legitimate requests for every public Node operation. The fixture
// validates them before proving the assertion guard precedes their handlers.
const bodies = {
  connect: {},
  'submit-intent': {submissionRef,
    attemptRef: {operation: 'submit', attemptId: 'workspace-submit-invocation'},
    intentCid: `sha256:${'f'.repeat(64)}`,
    kind: 'program', input: {}, parameters: null},
  'submit-named-intent': {submissionRef, requestName: 'workspace-original',
    attemptRef: {operation: 'submit', attemptId: 'workspace-named-submit-invocation'},
    intentCid: `sha256:${'f'.repeat(64)}`,
    kind: 'program', input: {}, parameters: null},
  'restart-intent': {submissionRef,
    attemptRef: {operation: 'submit', attemptId: 'workspace-restart-invocation'},
    intentCid: `sha256:${'f'.repeat(64)}`,
    kind: 'program', input: {}, parameters: null,
    unresolvedHistory: {acknowledgement: 'possible_prior_execution_and_effects',
      submissionRef: {nonce: 'prior-submission', epoch: {...submissionRef.epoch,
        epochNonce: 'c'.repeat(64), notBefore: 1_799_999_000_000,
        expiresAt: 1_800_000_000_000}}}},
  'lookup-submission': {submissionRef},
  check: {kind: 'text', scope: 'bound_input',
    input: {text: 'SELECT 1 AS n', format: 'sql'}, parameters: null},
  plan: {kind: 'program', input: {}, parameters: null,
    maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'static-explanation': {kind: 'program', input: {}, parameters: null,
    maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'inspect-run': {ref, maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'run-plan': {ref, maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'run-explanation': {ref, maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'run-explanation-context': {ref, maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'run-sample': {ref, selector: {step: {by: 'name', name: 'original'}, role: 'output'},
    maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  attach: {ref}, 'lookup-request': {requestId: 'saved-request'}, status: {ref},
  wait: {ref, until: null, since: null},
  'owner-observations': {ref, cursors: [], maxEntries: 10, maxWireBytes: 4096},
  cancel: {ref, cancelId: 'saved-cancel', expectedRevision: 1,
    attemptRef: {operation: 'cancel', attemptId: 'workspace-cancel-invocation'}},
  'lookup-cancellation': {ref, cancelId: 'saved-cancel', expectedRevision: 1},
  'resume-run': {ref, command: {version: 'actql-control-command/0.1', operation: 'resume',
    run_ref: ref, operation_id: 'saved-resume', expected_control_revision: 1,
    interval: {until: 'step', guards: null}, self_cid: ref.runDefinitionCid},
    maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'lookup-control-operation': {ref, operationRef: {run_ref: ref, operation_id: 'saved-resume',
    command_cid: ref.runDefinitionCid, accepted_from_revision: 1}, maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  reconcile: {ref},
  read: {ref, resultName: 'answer', format: 'jsonl', attemptId: 'saved-read'},
  'result-describe': {ref, resultName: 'answer', format: 'jsonl', attemptId: 'description',
    maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  'delivery-attempt': {ref, resultName: 'answer', attemptId: 'saved-read'},
  checkpoints: {after: '', limit: 10},
  'checkpoint-review': {checkpointCid: `sha256:${'c'.repeat(64)}`, maxBytes: 4096},
  resolve: {items: [{checkpointCid: `sha256:${'c'.repeat(64)}`,
    resolutionWire: '{}', approvalEvidenceWire: ''}]},
  'cancel-request': {requestId: 'saved-request'},
  resources: {resourceConnection: 'source', query: '', limit: 10},
  'resource-inspect': {resourceConnection: 'source', resource: 'orders', maxBytes: 4096},
  'resource-peek': {resourceConnection: 'source', resource: 'orders', fields: ['id'],
    maxRows: 2, maxBytes: 4096},
};

test('a connect request keeps its Workspace when the caller drops or replaces the assertion', () => {
  const selected: Partial<typeof connection> = {...connection};
  const captured = prepareClientHostRequest('connect', {connection: selected});
  assert.ok(captured);
  delete selected.workspaceId;
  assert.equal(clientWorkspaceMatches(captured.connection, 'workspace-B'), false);
  selected.workspaceId = 'workspace-B';
  assert.deepEqual(captured.body, {connection});
  assert.equal(clientWorkspaceMatches(captured.connection, 'workspace-A'), true);
  assert.equal(clientWorkspaceMatches(captured.connection, 'workspace-B'), false);
});

test('HTTP refuses the removed submit operation before authentication', async t => {
  const calls = await workspaceHttpRequests(t, 'matching');
  await calls.refused('submit', {connection, requestId: 'removed',
    kind: 'program', input: {}, parameters: null}, 404, 'UnknownClientOperation');
  assert.deepEqual(calls.authenticated, []);
  assert.deepEqual(calls.mapped, []);
  assert.deepEqual(calls.authorized, []);
});

for (const mapping of ['absent', 'mismatched', 'failed'] as const) {
  test(`HTTP: ${mapping} Workspace mapping rejects every operation before business access`, async t => {
    const calls = await workspaceHttpRequests(t, mapping);
    assert.deepEqual(Object.keys(bodies).sort(), [...nodeOperations].sort());
    for (const operation of nodeOperations) {
      const body = {connection, ...bodies[operation]};
      assert.equal(validClientBody(operation, body), true, operation);
      await calls.refused(operation, body, 403, 'ClientConnectionDenied');
    }
    assert.deepEqual(calls.authenticated, nodeOperations.map(() => 'Bearer workspace-fixture'));
    assert.deepEqual(calls.mapped, mapping === 'absent' ? [] : nodeOperations.map(() => 'authenticated-principal'));
    assert.deepEqual(calls.authorized, []);
  });
}

test('a matching Workspace still requires current authorization for connection and saved Run reads', async t => {
  const calls = await workspaceHttpRequests(t, 'matching');
  const reads = ['connect', 'attach', 'run-explanation', 'run-explanation-context', 'run-sample'] as const;
  for (const operation of reads) {
    await calls.refused(operation, {connection, ...bodies[operation]}, 403, 'ClientConnectionDenied');
  }
  assert.deepEqual(calls.mapped, reads.map(() => 'authenticated-principal'));
  assert.deepEqual(calls.authorized, reads.map(operation => ({
    operation, connection, principalId: 'authenticated-principal', ...(operation === 'connect' ? {} : {ref}),
  })));
});

test('HTTP Explanation returns the original Read on a foreign Run and a UTF-8 overflow', async t => {
  const {createServer} = await import('node:http');
  const {createFixtureClientHttpHandler} = await import('./fixtures/client-http-preparation.fixture.mjs');
  const {runExplanation} = await import('../../scripts/fixtures/explanation-facts-vectors.mjs');
  const original = {...ref, namespaceId: '元の名前空間'};
  const view = {...runExplanation, run_ref: original};
  const wire = JSON.stringify(view);
  const bytes = Buffer.byteLength(wire);
  assert.ok(bytes > wire.length);
  const events: string[] = [];
  const server = createServer(createFixtureClientHttpHandler({
    loopbackHttp: true,
    authenticate: () => 'principal',
    workspaceForPrincipal: () => connection.workspaceId,
    authorizeConnection: () => true,
    prepareRequest(_operation, body) {
      return {body, bindRequest() {}, beforeReply() {events.push('sending');},
        finish(outcome) {events.push(outcome);}};
    },
    async runExplanation(_input, consume) {
      events.push('reading');
      try { await consume(view); }
      finally { events.push('released'); }
    },
  }));
  t.after(() => {server.closeAllConnections(); server.close();});
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => {server.off('error', reject); resolve();});
  });
  const address = server.address();
  assert.ok(address && typeof address !== 'string');
  const read = (target: typeof original, maxWireBytes: number) =>
    fetch(`http://127.0.0.1:${address.port}/actql/client/0.1/run-explanation`, {
      method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer fixture'},
      body: JSON.stringify({connection, ...bodies['run-explanation'], ref: target, maxWireBytes}),
    });
  const exact = await read(original, bytes);
  assert.equal(exact.status, 200);
  assert.equal(await exact.text(), wire);
  assert.deepEqual(events.splice(0), ['reading', 'sending', 'released', 'returned']);
  const short = await read(original, bytes - 1);
  assert.equal(short.status, 413);
  assert.deepEqual(await short.json(), {code: 'RunExplanationReadLimit'});
  assert.deepEqual(events.splice(0), ['reading', 'released', 'failed']);
  const foreign = await read(ref, bytes);
  assert.equal(foreign.status, 500);
  assert.deepEqual(await foreign.json(), {code: 'ClientHostFailure'});
  assert.deepEqual(events, ['reading', 'released', 'failed']);
});
