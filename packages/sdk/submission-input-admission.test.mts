import assert from 'node:assert/strict';
import test from 'node:test';
import {connectInProcess} from './host-port.mjs';
import {connect, getSubmissionInput, getSubmissionOutcome} from './index.mjs';
import {submissionEpoch} from './submission-fixture.mjs';

const profile = {
  version: 'actql-client-host/0.1',
  durability: 'durable',
  scopeRef: 'sdk-input-admission',
  capabilities: ['aql-document'],
  submissionEpoch,
  limits: {
    maxReadWireBytes: 4096,
    maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096,
    maxRows: 10,
    maxBatchRows: 3,
    maxBatchRetainedValueBytes: 1024,
  },
};

test('Program and source submissions refuse unrepresentable input before transport', async t => {
  const localCalls: string[] = [];
  const remoteCalls: string[] = [];
  let credentialCalls = 0;
  t.mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1)!;
    remoteCalls.push(operation);
    assert.equal(operation, 'connect');
    return Response.json({...profile, mode: 'remote', owner: 'remote'});
  });
  const local = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation) {
      localCalls.push(operation);
      assert.equal(operation, 'connect');
      return {...profile, mode: 'local', owner: 'local'};
    },
  });
  t.after(() => local.close());
  const remote = await connect({
    mode: 'remote',
    endpoint: 'https://host.example/',
    token: () => {
      credentialCalls++;
      return 'fixture-token';
    },
  });
  t.after(() => remote.close());
  const connectionCredentials = credentialCalls;

  for (const client of [local, remote]) {
    const submissionRef = client.newSubmission({nonce: 'input-admission-fixture'});
    const program = {version: 'actql/0.1'};
    const source = 'SELECT @value AS answer';
    for (const value of [NaN, Infinity, -Infinity, -0, {toJSON: () => Infinity}]) {
      const parameters = {value: {nested: [value]}};
      await assert.rejects(client.start(program, {submissionRef, parameters}),
        {code: 'InvalidClientPayload'});
      await assert.rejects(client.startSource(source, {
        format: 'sql', submissionRef, parameters,
      }), {code: 'InvalidClientPayload'});
    }

    const invalidText = '\ud800';
    for (const [submit, expectedInput] of [
      [() => client.start({...program, id: invalidText}, {submissionRef}), {...program, id: invalidText}],
      [() => client.startSource(invalidText, {format: 'sql', submissionRef}), {text: invalidText, format: 'sql'}],
    ] as const) {
      await assert.rejects(submit(), error => {
        assert.ok(error instanceof Error && 'code' in error);
        assert.equal(error.code, 'SubmissionNotSent');
        assert.equal(getSubmissionOutcome(error), undefined);
        const original = getSubmissionInput(error);
        assert.deepEqual(original?.input, expectedInput);
        assert.deepEqual(original?.submissionRef, submissionRef);
        return true;
      });
    }
  }

  assert.deepEqual(localCalls, ['connect']);
  assert.deepEqual(remoteCalls, ['connect']);
  assert.equal(credentialCalls, connectionCredentials);
});
