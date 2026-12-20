import test from 'node:test';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {parse} from 'acorn';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {setTimeout as delay} from 'node:timers/promises';
import {createClientHttpHandler} from './client-http.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {installHttpRequestPreparation} from './http-request-preparation.mjs';
import {createEmbeddedHostRegistry} from './embedded-local-lifecycle.mjs';
import {fundedClientPreparation} from './funded-client-preparation.fixture.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {ClientError, connect} from '../../packages/sdk/index.mjs';
import {canonicalJson, connectInProcess} from '../../packages/sdk/host-port.mjs';
import {createDiagnosticObserver, diagnosticObserver} from
  '../host-common/diagnostic-observer.mjs';
import {resultDescriptionLimits} from '../../packages/client-wire/index.mjs';
import './http-required-preparation.test.mjs';

const ref = {namespaceId: 'namespace-a',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
function submissionRequest(connection, text = 'SELECT 1 AS n') {
  const intent = {kind: 'aql', input: {text, format: 'sql'}, parameters: null};
  return {connection, ...intent,
    submissionRef: {epoch: {version: 'actql-submission-epoch/0.1',
      authorityScopeCid: ref.authorityScopeCid, epochNonce: 'd'.repeat(64),
      notBefore: 0, expiresAt: 4102444800000, authenticator: 'e'.repeat(64)}, nonce: 'saved-id'},
    attemptRef: {operation: 'submit', attemptId: 'saved-attempt'},
    intentCid: 'sha256:' + createHash('sha256').update(canonicalJson({
      version: 'actql-submitted-intent/0.1', intent}, {dataKeys: true})).digest('hex')};
}

const state = {version: 'actql-run-state/0.1', run_id: 'run-a',
  status: 'succeeded', revision:0, updated_at: '2026-09-24T00:00:00.000Z',
  next_action: {kind: 'refresh_availability', results: ['answer']},
  result_available: false, result_availability: {answer: {
    state: 'unknown', observed_at: '2026-09-24T00:00:00.000Z',
    reason: 'verification_pending'}}};

// Transport outcome fixtures use the same installed Request owner as other
// HTTP callers. Missing preparation remains a separate installation refusal.
async function createFundedHttpHandler(t, options) {
  const wire = await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const body = JSON.parse(wire);
  const environment = moon.clientProgramCheckEnvironment(wire.trimEnd(),
    body.evidence_bundle_cid, false, false, true, true, false, false, false);
  assert.ok(environment);
  const funded = await fundedClientPreparation(t, {moon, environment, http: true});
  return createClientHttpHandler({...options, prepareRequest: funded.prepareRequest});
}

async function withServer(handler, run) {
  const server = createServer(handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  try {
    return await run(`http://127.0.0.1:${server.address().port}`);
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
}

test('epoch-bound submit has one outcome contract over HTTP and in-process', async t => {
  const profile = {version: 'actql-client-host/0.1', mode: 'local',
    owner: 'local', durability: 'durable', scopeRef: 'local-scope',
    capabilities: [], submissionEpoch: {version: 'actql-submission-epoch/0.1',
      authorityScopeCid: ref.authorityScopeCid, epochNonce: 'd'.repeat(64),
      notBefore: 0, expiresAt: 4102444800000, authenticator: 'e'.repeat(64)}, limits: {maxReadWireBytes: 4096,
      maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
      maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10,
      maxBatchRetainedValueBytes: 2048}};
  for (const scenario of ['accepted', 'held', 'refused', 'prepare-refused',
    'accepted-throw', 'accepted-client-error', 'accepted-public-code',
    'invalid-reply', 'foreign-held']) {
    for (const explicitId of [false, true]) {
      const outcomes = [];
      for (const transport of ['http', 'in-process']) {
        let sentId;
        let accepts = 0;
        const retained = new Map();
        const options = {
          authenticate: () => 'local-principal',
          authorizeConnection: () => true,
          negotiate: () => profile,
          maxRowBytes: 1024,
          // These controlled wire outcomes test the facade/transport contract;
          // real durable custody and preflight are tested by the bridge fixture.
          submitIntent: ({submissionRef, intentCid, attemptRef}) => {
            const recorded = outcome => ({kind: 'recorded', attemptRef, outcome});
            const requestId = submissionRef.nonce;
            sentId = requestId;
            if (scenario === 'prepare-refused' || scenario === 'refused') {
              return recorded({kind: scenario === 'prepare-refused' ? 'not_accepted' : 'preparation_failed',
                submissionRef, intentCid, problem: {code: scenario === 'prepare-refused'
                  ? 'ClientProgramRejected' : 'ClientRunStartDenied',
                classification: scenario === 'prepare-refused' ? 'operation_failed' : 'authorization'}});
            }
            accepts++;
            const admission = {ref, durability: 'durable', revision: 1};
            retained.set(requestId, admission);
            if (scenario === 'accepted-throw') throw new Error('DiskFailure');
            if (scenario === 'accepted-client-error') {
              throw new ClientError('ClientHostFailure');
            }
            if (scenario === 'accepted-public-code') {
              throw Object.assign(new Error('Late failure'),
                {code: 'ClientAdmissionJournalUnavailable'});
            }
            if (scenario === 'invalid-reply') return {kind: 'ready', submissionRef, intentCid, admission: {revision: 1}};
            if (scenario === 'held' || scenario === 'foreign-held') {
              return recorded({kind: 'held', submissionRef, intentCid, held: {kind: 'held', requestId: scenario === 'held' ? requestId :
                'another-request', prepareAttemptId: 'prepare-a',
              state: 'waiting_checkpoint', durability: 'durable',
              lookupExpiresAt: '2026-10-03T00:00:00.000Z',
              checkpoint: {checkpointId: 'prepare-a-preflight',
                checkpointCid: `sha256:${'c'.repeat(64)}`, kind: 'run_scope',
                expiresAt: '2026-10-02T00:00:00.000Z'}}});
            }
            return recorded({kind: 'ready', submissionRef, intentCid, admission});
          },
        };
        const exercise = async (client, endpoint) => {
          try {
            const execution = await client.start({version: 'actql/0.1'},
              explicitId ? {submissionRef: client.newSubmission({nonce: 'saved-id'})} : {});
            assert.deepEqual(execution.ref, ref);
            outcomes.push('accepted');
          } catch (error) {
            outcomes.push(error.code);
            if (scenario === 'prepare-refused' || scenario === 'refused') {
              assert.equal(error.outcome.kind, scenario === 'prepare-refused' ? 'not_accepted' : 'preparation_failed');
              assert.equal(error.outcome.problem.code, scenario === 'prepare-refused'
                ? 'ClientProgramRejected' : 'ClientRunStartDenied');
            }
            if (['SubmissionUnknown', 'RequestHeld'].includes(error.code)) {
              assert.equal(error.requestId, sentId);
              assert.ok(typeof sentId === 'string' && sentId.length > 0);
              assert.deepEqual(error.lookupContext,
                {endpoint, scopeRef: profile.scopeRef});
              assert.ok(retained.has(error.requestId));
            }
          } finally { client.close(); }
          assert.equal(accepts,
            ['refused', 'prepare-refused'].includes(scenario) ? 0 : 1);
        };
        if (transport === 'http') {
          await withServer(await createFundedHttpHandler(t, options), async base => {
            await exercise(await connect({mode: 'local', owner: 'local',
              endpoint: `${base}/`, token: 'local-token'}), `${base}/`);
          });
        } else {
          await exercise(await connectInProcess({mode: 'local', owner: 'local'},
            createNodeInProcessClientHost(options)), 'actql:embedded');
        }
      }
      const expected = scenario === 'accepted' ? 'accepted' :
        scenario === 'held' ? 'RequestHeld' :
        scenario === 'refused' ? 'SubmissionPreparationFailed' :
        scenario === 'prepare-refused' ? 'SubmissionNotAccepted' :
        'SubmissionUnknown';
      assert.deepEqual(outcomes, [expected, expected], scenario);
    }
  }
});

test('unsettled authentication diagnostics do not block refusal or grow forever',
  async t => {
    let calls = 0;
    let finish;
    const observe = () => {
      calls++;
      return new Promise(resolve => { finish = resolve; });
    };
    const options = {authenticate: () => { throw new Error('Unavailable'); },
      authorizeConnection: () => true, negotiate: () => {}, observe,
      maxRowBytes: 1024};
    const body = {connection: {mode: 'remote', owner: 'remote',
      runners: [], consentRefs: []}, ref};
    const port = createNodeInProcessClientHost(options);
    for (let request = 0; request < 50; request++) {
      await assert.rejects(port.perform('status', body),
        {code: 'ClientAuthenticationDenied'});
    }
    await withServer(await createFundedHttpHandler(t, options), async base => {
      const response = await fetch(`${base}/actql/client/0.1/status`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify(body), signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 403);
      assert.deepEqual(await response.json(), {code: 'ClientAuthenticationDenied'});
    });
    assert.equal(calls, 1);
    const sink = diagnosticObserver(observe);
    assert.equal(sink.status().active, 1);
    assert.equal(sink.status().queued, 32);
    assert.equal(sink.status().dropped, 18);
    sink.close();
    assert.equal(sink.status().queued, 0);
    assert.equal(sink.status().active, 1);
    finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(sink.status().active, 0);
  });

test('diagnostic delivery consumes throw and rejection without changing callers',
  async () => {
    for (const observe of [() => { throw new Error('SinkFailed'); },
      () => Promise.reject(new Error('SinkFailed'))]) {
      const sink = createDiagnosticObserver(observe, {maxQueued: 1});
      assert.equal(sink('event', {}), undefined);
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(sink.status().failures, 1);
      assert.equal(sink.status().active, 0);
      sink.close();
    }
  });

test('closing one diagnostic owner does not poison a later installation',
  async () => {
    let calls = 0;
    const observe = () => { calls++; };
    const first = diagnosticObserver(observe);
    first('before-close', {});
    first.close();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls, 0);
    const later = diagnosticObserver(observe);
    assert.notEqual(later, first);
    later('later-host', {});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls, 1);
    later.close();
  });

for (const boundary of ['authenticate', 'authorize_connection']) {
  test(`authorization faults stay private at ${boundary} on both ports`,
    async t => {
      for (const fault of [false, true]) {
        const cause = new Error('private authentication service detail');
        const observations = [];
        let invoked = 0;
        const deny = () => {
          if (fault) throw cause;
          return false;
        };
        const options = {
          authenticate: boundary === 'authenticate' ? deny : () => 'owner',
          authorizeConnection: boundary === 'authorize_connection'
            ? deny : () => true,
          observe: async (name, detail) => {
            observations.push({name, detail});
            throw new Error('DiagnosticSinkFailed');
          },
          negotiate: () => { invoked++; },
          observeRun: () => { invoked++; },
          maxRowBytes: 1024,
        };
        const body = {connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref};
        const code = boundary === 'authenticate'
          ? 'ClientAuthenticationDenied' : 'ClientConnectionDenied';
        await withServer(await createFundedHttpHandler(t, options), async base => {
          const response = await fetch(`${base}/actql/client/0.1/status`, {
            method: 'POST', headers: {'content-type': 'application/json'},
            body: JSON.stringify(body),
          });
          assert.equal(response.status, 403);
          assert.deepEqual(await response.json(), {code});
        });
        await assert.rejects(
          createNodeInProcessClientHost(options).perform('status', body),
          error => error.code === code && error.cause === undefined);
        assert.equal(invoked, 0);
        assert.equal(observations.length, fault ? 2 : 0);
        for (const {name, detail} of observations) {
          assert.equal(name, 'client_authorization_failed');
          assert.deepEqual(Object.keys(detail), ['failure']);
          assert.equal(detail.failure.cause, cause);
          assert.equal(detail.failure.operation, 'status');
          assert.equal(detail.failure.boundary, boundary);
        }
      }
    });
}

test('Client Host rejects missing authentication before touching state', async t => {
  let authorized = 0;
  const handler = await createFundedHttpHandler(t, {
    authenticate: () => undefined,
    authorizeConnection: () => { authorized++; return true; },
    maxRequestBytes: 512,
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        runners: [], consentRefs: []}, ref: {}}),
    });
    assert.equal(response.status, 403);
    assert.deepEqual(await response.json(), {code: 'ClientAuthenticationDenied'});
  });
  assert.equal(authorized, 0);
});

test('installed preparation cannot disappear before Run acceptance', async () => {
  let preparations = 0, admissions = 0;
  const handler = createClientHttpHandler({
    authenticate: () => 'principal-a', authorizeConnection: () => true,
    prepareRequest(operation) {
      assert.equal(operation, 'submit-intent');
      preparations++;
      return undefined;
    },
    submitIntent() { admissions++; return undefined; },
  });
  await withServer(handler, async base => {
    const connection = {mode: 'local', owner: 'local', runners: [], consentRefs: []};
    const response = await fetch(`${base}/actql/client/0.1/submit-intent`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify(submissionRequest(connection)),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(preparations, 1);
  assert.equal(admissions, 0);
});

test('Run start denial and changed request intent keep distinct HTTP errors',
  async t => {
    let code = 'ClientRunStartDenied';
    const handler = await createFundedHttpHandler(t, {
      authenticate: () => 'principal-a', authorizeConnection: () => true,
      submitIntent: () => { throw Object.assign(new Error(code), {code}); },
    });
    await withServer(handler, async base => {
      const connection = {mode: 'local', owner: 'local', runners: [], consentRefs: []};
      const send = () => fetch(`${base}/actql/client/0.1/submit-intent`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify(submissionRequest(connection)),
      });
      const denied = await send();
      assert.equal(denied.status, 403);
      assert.deepEqual(await denied.json(), {code: 'ClientRunStartDenied'});
      code = 'ClientRequestIntentConflict';
      const conflict = await send();
      assert.equal(conflict.status, 409);
      assert.deepEqual(await conflict.json(),
        {code: 'ClientRequestIntentConflict'});
    });
  });

test('Client Host rejects missing movement consent and oversized bodies', async t => {
  const handler = await createFundedHttpHandler(t, {
    authenticate: () => 'principal-a',
    authorizeConnection: () => false,
    maxRequestBytes: 1024,
  });
  await withServer(handler, async base => {
    const path = `${base}/actql/client/0.1/status`;
    const body = JSON.stringify({connection: {mode: 'hybrid', owner: 'cloud',
      runners: ['runner-a'], consentRefs: [],
      movementPolicyRef: 'metadata-only'}, ref}).padEnd(1024);
    const send = wire => fetch(path, {method: 'POST',
      headers: {'content-type': 'application/json'}, body: wire});
    const denied = await send(body);
    assert.equal(denied.status, 403);
    assert.deepEqual(await denied.json(), {code: 'ClientConnectionDenied'});
    const large = await send(body + ' ');
    assert.equal(large.status, 413);
  });
});

test('HTTP returns the unavailable check supplied by Host authorization', async t => {
  const outcome = {outcome: 'unavailable', correlation_ref: 'corr:denied-check',
    problem: {code: 'check_unavailable'}};
  const handler = await createFundedHttpHandler(t, {
    authenticate: () => 'principal-a',
    authorizeConnection: ({principalId, operation}) => {
      assert.equal(principalId, 'principal-a');
      assert.equal(operation, 'check');
      return {body: outcome};
    },
    check: () => assert.fail('a denied check cannot enter preparation'),
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/check`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'local', owner: 'local', runners: [], consentRefs: []},
        kind: 'text', scope: 'bound_input', input: {text: 'SELECT 1', format: 'sql'}, parameters: null}),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), outcome);
  });
});

test('malformed wire is rejected before connection authorization', async t => {
  let authorized = 0;
  const handler = await createFundedHttpHandler(t, {
    authenticate: () => 'principal-a',
    authorizeConnection: () => { authorized++; return true; },
  });
  await withServer(handler, async base => {
    const send = body => fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify(body),
    });
    const badModes = [
      {mode: 'remote', owner: 'cloud', runners: [], consentRefs: []},
      {mode: 'local', owner: 'local', runners: ['unapproved'],
        consentRefs: []},
      {mode: 'hybrid', owner: 'cloud', runners: ['runner-a'],
        consentRefs: []},
      {mode: 'remote', owner: 'remote', runners: [], consentRefs: [],
        unexpected: true},
    ];
    for (const connection of badModes) {
      const response = await send({connection, ref});
      assert.equal(response.status, 400);
      assert.deepEqual(await response.json(), {code: 'InvalidClientRequest'});
    }
    assert.equal((await send({connection: {mode: 'remote',
      owner: 'remote', runners: [], consentRefs: []},
    ref: {...ref, runDefinitionCid: 'opaque-handle'}})).status, 400);
    const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
    const body = Buffer.from(JSON.stringify(submissionRequest(connection, "SELECT 'é' AS n")), 'utf8');
    const accented = body.indexOf(Buffer.from('é'));
    assert.notEqual(accented, -1);
    body[accented + 1] = 0x28;
    const invalidUtf8 = await fetch(`${base}/actql/client/0.1/submit-intent`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body,
    });
    assert.equal(invalidUtf8.status, 400);
    assert.deepEqual(await invalidUtf8.json(), {code: 'InvalidClientRequest'});
  });
  assert.equal(authorized, 0);
});

test('Client Host negotiates a profile only after authentication and consent', async t => {
  const observed = [];
  const handler = await createFundedHttpHandler(t, {
    authenticate: authorization => authorization === 'Bearer scoped-token'
      ? 'principal-a' : undefined,
    authorizeConnection: facts => {
      observed.push(facts);
      return facts.connection.mode === 'remote';
    },
    negotiate: ({principalId, connection}) => ({
      version: 'actql-client-host/0.1', mode: connection.mode,
      owner: connection.owner, durability: 'volatile',
      scopeRef: principalId, capabilities: [],
      limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
        maxRowRetainedValueBytes: 1024,
        maxRetainedValueBytes: 4096, maxRows: 10,
        maxBatchRows: 3, maxBatchRetainedValueBytes: 1024},
    }),
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/connect`, {
      method: 'POST', headers: {authorization: 'Bearer scoped-token',
        'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        runners: [], consentRefs: []}}),
    });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).scopeRef, 'principal-a');
  });
  assert.equal(observed.length, 1);
  assert.equal(observed[0].principalId, 'principal-a');
});

test('Client Host binds a found request reply before sending its Run ref',
  async t => {
    let reply = {kind: 'found', requestId: 'saved-id', ref,
      durability: 'volatile',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'};
    const handler = await createFundedHttpHandler(t, {
      authenticate: () => 'principal-a',
      authorizeConnection: () => true,
      lookupRequest: () => {
        if (reply instanceof Error) throw reply;
        return reply;
      },
    });
    await withServer(handler, async base => {
      const send = () => fetch(`${base}/actql/client/0.1/lookup-request`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, requestId: 'saved-id'}),
      });
      assert.deepEqual(await (await send()).json(), reply);
      reply = {...reply, requestId: 'OTHER'};
      const foreign = await send();
      assert.equal(foreign.status, 500);
      assert.deepEqual(await foreign.json(), {code: 'ClientHostFailure'});
      reply = {kind: 'not_found'};
      assert.deepEqual(await (await send()).json(), reply);
      reply = {kind: 'unknown', reason: 'store_query_failed'};
      assert.deepEqual(await (await send()).json(), reply);
      reply = Object.assign(new Error('ClientRequestLookupDenied'),
        {code: 'ClientRequestLookupDenied'});
      const denied = await send();
      assert.equal(denied.status, 403);
      assert.deepEqual(await denied.json(),
        {code: 'ClientRequestLookupDenied'});
    });
  });

test('Client Host rejects foreign admissions and invalid attempt evidence',
  async t => {
    const connection = {mode: 'remote', owner: 'remote',
      runners: [], consentRefs: []};
    let admission = {ref, durability: 'volatile', revision: 1};
    let attempt = {kind: 'not_found'};
    const {connection: _, ...intent} = submissionRequest(connection);
    const {attemptRef, submissionRef, intentCid} = intent;
    const issued = () => ({kind: 'recorded', attemptRef,
      outcome: {kind: 'ready', submissionRef, intentCid, admission}});
    const handler = await createFundedHttpHandler(t, {
      authenticate: () => 'principal-a',
      authorizeConnection: () => true,
      submitIntent: issued,
      attach: () => admission,
      deliveryAttempt: () => attempt,
    });
    await withServer(handler, async base => {
      const send = (operation, fields) => fetch(
        `${base}/actql/client/0.1/${operation}`, {
          method: 'POST', headers: {'content-type': 'application/json'},
          body: JSON.stringify({connection, ...fields}),
        });
      const submit = () => send('submit-intent', intent);
      assert.deepEqual(await (await submit()).json(), issued());
      admission = {...admission, ref: {...ref,
        runDefinitionCid: `sha256:${'c'.repeat(64)}`}};
      assert.deepEqual(await (await submit()).json(), issued());
      const foreignAttach = await send('attach', {ref});
      assert.equal(foreignAttach.status, 500);
      assert.deepEqual(await foreignAttach.json(),
        {code: 'ClientHostFailure'});
      admission = {...admission, revision: -1};
      const malformedSubmit = await submit();
      assert.equal(malformedSubmit.status, 500);
      assert.deepEqual(await malformedSubmit.json(),
        {code: 'ClientHostFailure'});
      assert.deepEqual(await (await send('delivery-attempt', {ref,
        resultName: 'answer', attemptId: 'read-a'})).json(), attempt);
      attempt = {kind: 'found', attempt: {attempt_id: 'OTHER'},
        record: {}, hostReleaseReceipt: {}};
      const foreignAttempt = await send('delivery-attempt', {ref,
        resultName: 'answer', attemptId: 'read-a'});
      assert.equal(foreignAttempt.status, 500);
      assert.deepEqual(await foreignAttempt.json(),
        {code: 'ClientHostFailure'});
    });
  });

test('Client Host returns the issued status and wait replies', async t => {
  const connection = {mode: 'remote', owner: 'remote',
    runners: [], consentRefs: []};
  const handler = await createFundedHttpHandler(t, {
    authenticate: () => 'principal-a',
    authorizeConnection: () => true,
    observeRun: () => state,
    wait: () => state,
  });
  await withServer(handler, async base => {
    const send = operation => fetch(
      `${base}/actql/client/0.1/${operation}`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection, ref,
          ...(operation === 'wait' ? {until: null, since: null} : {})}),
      });
    for (const operation of ['status', 'wait']) {
      assert.deepEqual(await (await send(operation)).json(), state);
    }
  });
});

test('known status refusal and unknown faults classify equally on both ports',
  async t => {
    const connection = {mode: 'remote', owner: 'remote',
      runners: [], consentRefs: []};
    let cause = Object.assign(new Error('RunStateAccessDenied'),
      {code: 'RunStateAccessDenied'});
    const options = {authenticate: () => 'principal-a',
      authorizeConnection: () => true,
      negotiate: () => ({version: 'actql-client-host/0.1',
        mode: 'remote', owner: 'remote', durability: 'volatile',
        scopeRef: 'principal-a', capabilities: [], limits: {
          maxReadWireBytes: 4096, maxRowWireBytes: 1024,
          maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
          maxRows: 10, maxBatchRows: 10,
          maxBatchRetainedValueBytes: 2048}}),
      observeRun: () => { throw cause; },
      cancel: () => { throw cause; }, maxRowBytes: 1024};
    const port = createNodeInProcessClientHost(options);
    await withServer(await createFundedHttpHandler(t, options), async base => {
      const send = () => fetch(`${base}/actql/client/0.1/status`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection, ref}),
      });
      for (const [error, status, code] of [
        [cause, 403, 'RunStateAccessDenied'],
        [Object.assign(new Error('InvalidWaitCondition'),
          {code: 'InvalidWaitCondition'}), 400, 'InvalidWaitCondition'],
        [Object.assign(new Error('InvalidWaitRevision'),
          {code: 'InvalidWaitRevision'}), 400, 'InvalidWaitRevision'],
        [Object.assign(new Error('WaitAborted'),
          {code: 'WaitAborted'}), 408, 'WaitAborted'],
        [Object.assign(new Error('WaitTimeout'),
          {code: 'WaitTimeout'}), 408, 'WaitTimeout'],
        [Object.assign(new Error('Storage detail'),
          {code: 'PrivateStorageFailure'}), 500, 'ClientHostFailure'],
        [new ClientError('PrivateStorageFailure'),
          500, 'ClientHostFailure'],
        [new Error('Unclassified failure'), 500, 'ClientHostFailure'],
      ]) {
        cause = error;
        const response = await send();
        assert.equal(response.status, status);
        assert.deepEqual(await response.json(), {code});
        await assert.rejects(port.perform('status', {connection, ref}),
          error => {
            assert.ok(error instanceof ClientError);
            assert.equal(error.code, code);
            assert.equal(error.message, code);
            assert.equal(error.status, status);
            assert.equal(error.cause, undefined);
            assert.equal(error.stack, undefined);
            return true;
          });
      }
      cause = Object.assign(new Error('ClientRunCancellationDenied'),
        {code: 'ClientRunCancellationDenied'});
      const denied = await fetch(`${base}/actql/client/0.1/cancel`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection, ref, cancelId: 'original-cancel', expectedRevision: 6,
          attemptRef: {operation: 'cancel', attemptId: 'http-invocation'}}),
      });
      assert.equal(denied.status, 403);
      assert.deepEqual(await denied.json(),
        {code: 'ClientRunCancellationDenied'});
      await assert.rejects(port.perform('cancel', {connection, ref, cancelId: 'original-cancel', expectedRevision: 6,
          attemptRef: {operation: 'cancel', attemptId: 'http-invocation'}}),
        {code: 'ClientRunCancellationDenied'});
    });
  });

test('cancel and reconcile classify synchronous and asynchronous Host faults',
  async t => {
    const connection = {mode: 'remote', owner: 'remote',
      runners: [], consentRefs: []};
    let fault = () => {};
    const options = {authenticate: () => 'principal-a',
      authorizeConnection: () => true,
      negotiate: () => ({version: 'actql-client-host/0.1',
        mode: 'remote', owner: 'remote', durability: 'volatile',
        scopeRef: 'principal-a', capabilities: [], limits: {
          maxReadWireBytes: 4096, maxRowWireBytes: 1024,
          maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
          maxRows: 10, maxBatchRows: 10,
          maxBatchRetainedValueBytes: 2048}}),
      cancel: () => fault(), reconcile: () => fault(), maxRowBytes: 1024};
    const port = createNodeInProcessClientHost(options);
    await withServer(await createFundedHttpHandler(t, options), async base => {
      for (const operation of ['cancel', 'reconcile']) {
        const body = {connection, ref, ...(operation === 'cancel'
          ? {cancelId: 'original-cancel', expectedRevision: 6,
          attemptRef: {operation: 'cancel', attemptId: 'http-invocation'}} : {})};
        for (const ErrorType of [Error, ClientError]) {
          for (const asynchronous of [false, true]) {
            for (const [sourceCode, publicCode, status] of [
              ['RunStateAccessDenied', 'RunStateAccessDenied', 403],
              ['PrivateStorageFailure', 'ClientHostFailure', 500],
            ]) {
              const cause = ErrorType === ClientError
                ? new ClientError(sourceCode)
                : Object.assign(new Error(sourceCode), {code: sourceCode});
              fault = asynchronous ? () => Promise.reject(cause)
                : () => { throw cause; };
              const response = await fetch(
                `${base}/actql/client/0.1/${operation}`, {
                  method: 'POST',
                  headers: {'content-type': 'application/json'},
                  body: JSON.stringify(body),
                });
              assert.equal(response.status, status);
              assert.deepEqual(await response.json(), {code: publicCode});
              await assert.rejects(
                port.perform(operation, body), error => {
                  assert.ok(error instanceof ClientError);
                  assert.equal(error.code, publicCode);
                  assert.equal(error.message, publicCode);
                  assert.equal(error.status, status);
                  assert.equal(error.cause, undefined);
                  assert.equal(error.stack, undefined);
                  return true;
                });
            }
          }
        }
      }
    });
  });

test('reconcile returns the same Host reply over HTTP and in-process', async t => {
  const connection = {mode: 'local', owner: 'local', runners: [], consentRefs: []};
  let reply;
  let calls = 0;
  const options = {authenticate: () => 'principal-a',
    authorizeConnection: () => true, negotiate: () => {},
    reconcile: () => { calls++; return reply; }, maxRowBytes: 1024};
  const port = createNodeInProcessClientHost(options);
  await withServer(await createFundedHttpHandler(t, options), async base => {
    const request = () => fetch(`${base}/actql/client/0.1/reconcile`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection, ref}),
    });
    for (reply of [state,
      {...state, status: 'needs_reconciliation',
        next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}},
      {...state, status: 'needs_reconciliation',
        next_action: {kind: 'reconcile', effects: ['write']}}]) {
      const response = await request();
      assert.equal(response.status, 200);
      assert.deepEqual(await response.json(), reply);
      assert.deepEqual(await port.perform('reconcile', {connection, ref}), reply);
    }
    assert.equal(calls, 6);
  });
});

test('local-owned Hybrid Cloud ref reaches Host authorization before use',
  async t => {
    const authorized = [];
    const handler = await createFundedHttpHandler(t, {
      authenticate: () => 'principal-a',
      authorizeConnection: facts => {
        authorized.push(facts.connection.cloudConnectionRef);
        return facts.connection.cloudConnectionRef === 'registered-cloud-a';
      },
      negotiate: ({connection}) => ({
        version: 'actql-client-host/0.1', mode: connection.mode,
        owner: connection.owner, durability: 'volatile',
        scopeRef: 'principal-a', capabilities: [],
        limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
          maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
          maxRows: 10, maxBatchRows: 3,
          maxBatchRetainedValueBytes: 1024},
      }),
    });
    await withServer(handler, async base => {
      const send = connection => fetch(`${base}/actql/client/0.1/connect`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection}),
      });
      const connection = {mode: 'hybrid', owner: 'local',
        consentRefs: ['grant-a'], runners: [],
        movementPolicyRef: 'movement-a',
        cloudConnectionRef: 'registered-cloud-a'};
      assert.equal((await send(connection)).status, 200);
      assert.equal((await send({...connection,
        cloudConnectionRef: undefined})).status, 400);
      assert.equal((await send({...connection,
        cloudConnectionRef: 'foreign-cloud'})).status, 403);
    });
    assert.deepEqual(authorized,
      ['registered-cloud-a', 'foreign-cloud']);
  });

test('wait disconnect ends only its observation and releases its listener',
  {timeout: 10000}, async t => {
    const connection = {mode: 'remote', owner: 'remote',
      runners: [], consentRefs: []};
    const responses = [];
    let entered;
    const waiting = new Promise(resolve => { entered = resolve; });
    let released;
    const release = new Promise(resolve => { released = resolve; });
    let active = 0;
    let waitCalls = 0;
    let cancelCalls = 0;
    let normal = false;
    const observedSignals = [];
    const handler = await createFundedHttpHandler(t, {
      authenticate: () => 'principal-a',
      authorizeConnection: () => true,
      attach: () => ({ref, durability: 'volatile', revision: 1}),
      cancel: () => { cancelCalls++; return {accepted: true}; },
      wait: ({signal}) => {
        waitCalls++;
        observedSignals.push(signal);
        if (normal) return state;
        return new Promise((resolve, reject) => {
          active++;
          const onAbort = () => {
            active--;
            released();
            reject(new Error('WaitObservationAborted'));
          };
          signal.addEventListener('abort', onAbort, {once: true});
          entered();
          if (signal.aborted) onAbort();
        });
      },
    });
    await withServer((request, response) => {
      responses.push(response);
      return handler(request, response);
    }, async base => {
      const path = operation => `${base}/actql/client/0.1/${operation}`;
      const send = (operation, fields, signal) => fetch(path(operation), {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection, ...fields}), signal,
      });
      const controller = new AbortController();
      const pending = send('wait', {ref, until: null, since: null}, controller.signal);
      await waiting;
      assert.equal(active, 1);
      controller.abort();
      await assert.rejects(pending, {name: 'AbortError'});
      await release;
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(active, 0);
      assert.equal(responses[0].listenerCount('close'), 0);
      assert.equal(observedSignals[0].aborted, true);
      assert.equal(cancelCalls, 0);

      const alreadyAborted = AbortSignal.abort();
      await assert.rejects(send('wait', {ref, until: null, since: null},
        alreadyAborted), {name: 'AbortError'});
      assert.equal(waitCalls, 1);
      assert.deepEqual(await (await send('attach', {ref})).json(),
        {ref, durability: 'volatile', revision: 1});
      normal = true;
      const normalController = new AbortController();
      const completed = await send('wait', {ref, until: null, since: null},
        normalController.signal);
      assert.deepEqual(await completed.json(), state);
      normalController.abort();
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(observedSignals[1].aborted, false);
      assert.equal(responses.at(-1).listenerCount('close'), 0);
      assert.equal(waitCalls, 2);
      assert.equal(cancelCalls, 0);
    });
  });


test('HTTP Request preparation retains the original through aliases and finishes after dispatch', async () => {
  const events = [];
  let original, derived;
  const handler = createClientHttpHandler({
    authenticate() {events.push('authenticate'); return 'original-principal';},
    authorizeConnection() {events.push('authorize'); return true;},
    async prepareRequest(operation, request) {
      assert.equal(operation, 'status');
      assert.ok(Object.isFrozen(request));
      original = request;
      events.push('prepare');
      await Promise.resolve();
      return {body: request, beforeReply() {events.push('before-reply');},
        bindRequest(value) {derived = value; events.push('bind');},
        finish(terminal) {assert.equal(terminal, 'returned'); events.push('finish');}};
    },
    async observeRun(request) {
      assert.strictEqual(request, derived);
      assert.equal(request.principalId, original.principalId);
      assert.strictEqual(request.connection, original.connection);
      events.push('dispatch');
      await Promise.resolve();
      return state;
    },
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), state);
  });
  assert.deepEqual(events, ['authenticate', 'authorize', 'prepare', 'bind', 'dispatch', 'before-reply', 'finish']);
});

test('HTTP Request preparation failure cannot dispatch or become a known refusal', async () => {
  let dispatches = 0;
  const handler = createClientHttpHandler({authenticate: () => 'principal',
    authorizeConnection: () => true,
    prepareRequest() {throw new TypeError('OriginalPreparationFailure');},
    observeRun() {dispatches++; return state;},
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(dispatches, 0);
});


test('HTTP funded snapshot and typed intent retain the same Request and failed cleanup owner', async () => {
  // Explicit manager/compiler ports isolate ingress correspondence. This does
  // not claim Resource admission, a real Host or durable Run acceptance.
  const registry = createEmbeddedHostRegistry(() => true);
  const host = {}, installation = {}, originals = {host, installation, generation: host};
  registry.registerPreparation(host, installation, host);
  const receipt = {}, input = {text: 'SELECT 1 AS n', format: 'sql'};
  const connection = Object.freeze({mode: 'remote', owner: 'remote',
    consentRefs: Object.freeze([]), runners: Object.freeze([])});
  const request = Object.freeze({principalId: 'principal', connection,
    kind: 'aql', input, parameters: null});
  let body, active = false, failure;
  const events = [];
  const manager = {
    beforeSourceSnapshot(kind, supplied, options, originalConnection) {
      assert.equal(kind, 'aql'); assert.strictEqual(supplied, input);
      assert.strictEqual(options, request); assert.strictEqual(originalConnection, connection);
      active = true; events.push('before'); return receipt;
    },
    captureSourceSnapshot(original, value, capture) {
      assert.strictEqual(original, receipt); assert.strictEqual(value, request);
      events.push('snapshot'); return capture(value, () => assert.ok(active));
    },
    assertSourceSnapshotCurrent(original) {assert.strictEqual(original, receipt); events.push('current');},
    bindSourceSnapshot(original, captured) {
      assert.strictEqual(original, receipt); assert.ok(Object.isFrozen(captured.input));
      body = captured; events.push('body');
    },
    bindSourceRequest(original, captured, supplied) {
      assert.strictEqual(original, receipt); assert.strictEqual(captured, body);
      assert.strictEqual(supplied, request); events.push('request');
    },
    intentCid(original, captured) {
      assert.strictEqual(original, receipt); assert.strictEqual(captured, body); events.push('intent');
    },
    finishSourceProducer(original, terminal) {
      assert.strictEqual(original, receipt); events.push(terminal);
      if (failure !== undefined) throw failure;
      active = false;
    },
  };
  const prepare = installHttpRequestPreparation({requestPreparation: () => manager,
    beforeResultPublicationOperation(operation) {assert.equal(operation, 'submit-intent'); events.push('operation');},
    assertResultPublicationCurrent() {assert.fail('Failed dispatch keeps its original primary');},
  }, registry, originals);
  const lifetime = prepare('submit-intent', request);
  const derived = {...lifetime.body};
  lifetime.bindRequest(derived);
  assert.strictEqual(registry.originalSourceRequest(host, installation, host, derived), request);
  assert.notStrictEqual(body.input, input);
  input.text = 'caller changed after capture';
  assert.equal(body.input.text, 'SELECT 1 AS n');
  failure = new Error('OriginalProducerCleanupPending');
  assert.doesNotThrow(() => lifetime.finish('failed'));
  assert.equal(active, true); // This explicit manager still owns failed cleanup.
  await Promise.resolve();
  assert.throws(() => registry.originalSourceRequest(host, installation, host, derived),
    /InstalledHostPreparationChanged/);
  failure = undefined;
  lifetime.finish('failed');
  assert.equal(active, false);
  assert.deepEqual(events, ['operation', 'before', 'snapshot', 'current', 'body', 'request', 'intent', 'failed', 'failed']);
});


test('selected HTTP Request preparation cannot fall back after an absent carrier', async () => {
  let dispatches = 0;
  const handler = createClientHttpHandler({authenticate: () => 'principal',
    authorizeConnection: () => true, prepareRequest() {},
    observeRun() {dispatches++; return state;},
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(dispatches, 0);
});


test('HTTP publication current refusal keeps its primary and still finishes the original producer', () => {
  const registry = createEmbeddedHostRegistry(() => true);
  const host = {}, installation = {}, originals = {host, installation, generation: host};
  registry.registerPreparation(host, installation, host);
  const request = Object.freeze({kind: 'aql', input: {text: 'SELECT 1 AS n', format: 'sql'},
    parameters: null, connection: Object.freeze({mode: 'remote', owner: 'remote',
      consentRefs: Object.freeze([]), runners: Object.freeze([])})});
  const primary = new Error('OriginalPublicationCurrentRefused');
  const receipt = {}, finishes = [], events = [];
  const preparation = {requestPreparation: () => ({
    beforeSourceSnapshot() {events.push('snapshot'); return receipt;},
    captureSourceSnapshot(original, value, capture) {assert.strictEqual(original, receipt); return capture(value);},
    assertSourceSnapshotCurrent() {}, bindSourceSnapshot() {}, bindSourceRequest() {}, intentCid() {},
    finishSourceProducer(original, terminal) {assert.strictEqual(original, receipt); finishes.push(terminal);},
  }), beforeResultPublicationOperation(operation) {assert.equal(operation, 'submit-intent'); events.push('operation');},
  assertResultPublicationCurrent() {throw primary;}};
  const prepare = installHttpRequestPreparation(preparation, registry, originals);
  const original = prepare('submit-intent', request);
  assert.throws(() => original.beforeReply(), error => error === primary);
  original.finish('failed');
  assert.deepEqual(events, ['operation', 'snapshot']);
  assert.deepEqual(finishes, ['failed']);
  preparation.beforeResultPublicationOperation = () => {throw primary;};
  const refusedRequest = Object.freeze({...request});
  assert.throws(() => prepare('submit-intent', refusedRequest), error => error === primary);
  assert.deepEqual(events, ['operation', 'snapshot']);
});


// Existing state-port fixture. The Result tests below use the imported handler.
async function httpHandlerWithStatePort() {
  const file = new URL('./client-http.mjs', import.meta.url);
  const source = await readFile(file, 'utf8');
  const ast = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const imports = ast.body.filter(node => node.type === 'ImportDeclaration');
  let projected = source;
  for (const node of [...imports].reverse()) {
    const state = `export const refuseUnownedRunState = (service, request) => service.observe(request);`;
    const specifier = node.source.value === '../host-common/run-state-access.mjs'
      ? 'data:text/javascript;base64,' + Buffer.from(state).toString('base64')
      : new URL(node.source.value, file).href;
    projected = projected.slice(0, node.source.start) + JSON.stringify(specifier) +
      projected.slice(node.source.end);
  }
  return (await import('data:text/javascript;base64,' +
    Buffer.from(projected).toString('base64'))).createClientHttpHandler;
}

test('HTTP read response close releases its original Request when end callback is absent',
  {timeout: 10000}, async () => {
    const events = [];
    const finishes = [];
    let handlerSettled = false, originalEndCallback;
    let responseClosed;
    const closed = new Promise(resolve => { responseClosed = resolve; });
    const handler = createClientHttpHandler({
      authenticate: () => 'principal', authorizeConnection: () => true,
      prepareRequest(operation, original) {
        assert.equal(operation, 'read');
        return {body: original, bindRequest() {}, beforeReply() {},
          finish(terminal) {finishes.push(terminal); events.push('request-finished');}};
      },
      async deliverResult(request, sink, signal) {
        assert.equal(request.resultName, 'answer');
        assert.equal(signal.aborted, false);
        await sink.write(Buffer.from('{"value":1}\n'));
        await sink.finish();
        events.push('delivery-port-returned');
      },
    });
    await withServer((request, response) => {
      const end = response.end;
      response.end = function(...args) {
        originalEndCallback = args.at(-1);
        assert.equal(typeof originalEndCallback, 'function');
        events.push('native-end-invoked');
        // Exercise callback loss at the existing physical edge. The original
        // native end still runs, and its real close event is observed. The
        // selected original callback is never invoked by this fixture.
        return Reflect.apply(end, this, args.slice(0, -1));
      };
      response.once('close', () => {
        events.push('native-response-close');
        assert.equal(response.writableEnded, true);
        responseClosed();
      });
      handler(request, response).then(() => {
        handlerSettled = true; events.push('handler-returned');
      });
    }, async base => {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'read-end-close'}),
        signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 200);
      assert.equal(await response.text(), '{"value":1}\n\x1e');
      await closed;
      await new Promise(resolve => setImmediate(resolve));
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(typeof originalEndCallback, 'function');
      assert.deepEqual(events.slice(0, 3), [
        'delivery-port-returned', 'native-end-invoked', 'native-response-close']);
      assert.equal(handlerSettled, true, 'Original HTTP handler must settle after physical response close without inventing an end callback ACK');
      assert.deepEqual(finishes, ['failed']);
    });
  });

// The same whole-handler component, with real ServerResponse callback/close
// events and explicit delivery/preparation ports; no Result authority is issued.
async function httpReadSettlement(mode, edge = 'end') {
  const primary = new Error('OriginalResponseFailure');
  const late = new Error('LateNativeCallbackFailure');
  const finishes = [], destroys = [], physicalErrors = [];
  let originalCallback, nativeCallbacks = 0, writes = 0, responseObject;
  const acknowledgements = [];
  let ended;
  const handlerEnded = new Promise(resolve => { ended = resolve; });
  const handler = createClientHttpHandler({
    authenticate: () => 'principal', authorizeConnection: () => true,
    prepareRequest(_operation, original) {
      return {body: original, bindRequest() {}, beforeReply() {},
        finish(terminal) {finishes.push(terminal);}};
    },
    async deliverResult(_request, sink) {
      await sink.write(Buffer.from('{"value":1}\n'));
      acknowledgements.push('body');
      await sink.finish();
      acknowledgements.push('finish');
    },
  });
  await withServer((request, response) => {
    responseObject = response;
    // Retain the physical error for identity assertions; this fixture owns it.
    response.on('error', error => { physicalErrors.push(error); });
    const end = response.end, destroy = response.destroy;
    response.destroy = function(error) {
      destroys.push(error);
      return Reflect.apply(destroy, this, [error]);
    };
    if (edge === 'end') response.end = function(...args) {
      originalCallback = args.at(-1);
      assert.equal(typeof originalCallback, 'function');
      if (mode === 'native-ack') {
        args[args.length - 1] = function(...callbackArgs) {
          nativeCallbacks++;
          return Reflect.apply(originalCallback, this, callbackArgs);
        };
        return Reflect.apply(end, this, args);
      }
      const answer = Reflect.apply(end, this, args.slice(0, -1));
      if (mode === 'error-first') response.emit('error', primary);
      return answer;
    };
    else {
      const write = response.write;
      response.write = function(...args) {
        writes++;
        if (writes !== (edge === 'body' ? 1 : 2)) return Reflect.apply(write, this, args);
        originalCallback = args.at(-1);
        assert.equal(typeof originalCallback, 'function');
        const answer = Reflect.apply(write, this, args.slice(0, -1));
        response.destroy();
        return answer;
      };
    }
    handler(request, response).then(ended);
  }, async base => {
    // Transport failure is not classified as a known refusal or successful
    // delivery here. The assertions concern the original handler's lifetime.
    try {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'read-end-settlement'}),
        signal: AbortSignal.timeout(2000),
      });
      await response.arrayBuffer();
    } catch {}
    const handlerDeadline = new AbortController();
    try {
      await Promise.race([handlerEnded, delay(2000, undefined, {signal: handlerDeadline.signal}).then(() => {
        assert.fail('The original Request did not return after the HTTP response closed');
      })]);
    } finally {handlerDeadline.abort();}
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(finishes, [mode === 'native-ack' ? 'returned' : 'failed']);
    assert.equal(nativeCallbacks, mode === 'native-ack' ? 1 : 0);
    assert.deepEqual(acknowledgements, edge === 'body' ? [] : edge === 'finish' ? ['body'] : ['body', 'finish']);
    assert.equal(responseObject.listenerCount('close'), 0);
    assert.equal(responseObject.listenerCount('error'), 1); // Only fixture owner.
    if (mode === 'error-first') assert.strictEqual(destroys[0], primary);
    if (mode !== 'native-ack') {
      const before = [...destroys];
      // Deliberately late/duplicate callbacks are fault DATA after physical
      // close and original lifetime settlement, never a synthetic native ACK.
      originalCallback();
      originalCallback(late);
      await new Promise(resolve => setImmediate(resolve));
      assert.deepEqual(finishes, ['failed']);
      assert.deepEqual(destroys, before);
    }
    return {finishes, physicalErrors};
  });
}

test('HTTP read native end callback ACK releases its Request and listeners',
  {timeout: 10000}, () => httpReadSettlement('native-ack'));

test('HTTP read close rejects once and ignores late duplicate end callbacks',
  {timeout: 10000}, () => httpReadSettlement('close-first'));

test('HTTP read response error retains its primary through close and late callbacks',
  {timeout: 10000}, () => httpReadSettlement('error-first'));

for (const edge of ['body', 'finish']) {
  test(`HTTP read closes with an unacknowledged ${edge} write and releases the Request`,
    {timeout: 10000}, () => httpReadSettlement('close-first', edge));
}

for (const operation of ['read', 'result-describe', 'delivery-attempt']) {
  test(`HTTP Result ${operation} binds its prepared Request before service entry`,
    {timeout: 10000}, async () => {
      // Actual ingress and registry association, with explicit service and
      // preparation ports. This does not issue Core capacity or a real Run.
      const registry = createEmbeddedHostRegistry(() => true);
      const host = {}, installation = {}, originals = {host, installation, generation: host};
      registry.registerPreparation(host, installation, host);
      let originalRequest;
      const entered = [];
      const primary = new Error('OriginalServiceBoundaryFailure');
      const preparation = {
        requestPreparation() {return Object.freeze({});},
        beforeResultPublicationOperation(actual) {
          assert.equal(actual, operation);
          registry.assertSourceRequest(host, installation, host, originalRequest);
        },
        assertResultPublicationCurrent() {},
      };
      const prepare = installHttpRequestPreparation(preparation, registry, originals);
      const atService = request => {
        assert.strictEqual(registry.originalSourceRequest(host, installation, host, request),
          originalRequest);
        assert.deepEqual(operation === 'delivery-attempt' ? request.ref : request.indexKey, originalRequest.ref);
        assert.equal(request.principalId, originalRequest.principalId);
        assert.equal(request.resultName, originalRequest.resultName);
        assert.equal(request.attemptId, originalRequest.attemptId);
        entered.push(request);
        throw primary;
      };
      const handler = createClientHttpHandler({
        authenticate: () => 'original-principal', authorizeConnection: () => true,
        prepareRequest(actual, request) {
          originalRequest = request;
          return prepare(actual, request);
        },
        ...(operation === 'result-describe' ? {describeResult: atService} : {}),
        ...(operation === 'delivery-attempt' ? {deliveryAttempt: atService} : {}),
        ...(operation === 'read' ? {deliverResult: atService} : {}),
      });
      await withServer(handler, async base => {
        const response = await fetch(`${base}/actql/client/0.1/${operation}`, {
          method: 'POST', headers: {'content-type': 'application/json'},
          body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
            runners: [], consentRefs: []}, ref, resultName: 'answer',
            ...(operation === 'delivery-attempt' ? {} : {format: 'jsonl'}),
            ...(operation === 'result-describe' ? resultDescriptionLimits : {}),
            attemptId: 'same-prepared-request'}),
          signal: AbortSignal.timeout(2000),
        });
        // The deliberately failing service remains an unknown Host failure.
        // The assertion is same-original linkage before service work, not a
        // successful read or a known business non-acceptance classification.
        assert.equal(response.status, 500);
        assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
        assert.equal(entered.length, 1);
        await new Promise(resolve => setImmediate(resolve));
        assert.throws(() => registry.originalSourceRequest(host, installation, host, entered[0]),
          {code: 'InstalledHostPreparationChanged'});
      });
    });
}

test('HTTP Result bind failure prevents service entry and finishes only its original Request',
  {timeout: 10000}, async () => {
    const primary = new Error('OriginalResultRequestBindFailure');
    const terminals = [];
    let services = 0, binds = 0;
    const handler = createClientHttpHandler({
      authenticate: () => 'original-principal', authorizeConnection: () => true,
      prepareRequest(_operation, body) {
        return {body, beforeReply() {assert.fail('Failed bind cannot publish');},
          bindRequest() {binds++; throw primary;},
          finish(terminal) {terminals.push(terminal);}};
      },
      deliverResult() {services++; assert.fail('UnboundResultService');},
    });
    await withServer(handler, async base => {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'failed-original-bind'}),
        signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 500);
      assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
    });
    assert.equal(binds, 1);
    assert.equal(services, 0);
    assert.deepEqual(terminals, ['failed']);
  });

test('HTTP status service binds its prepared Request before fallback observation',
  {timeout: 10000}, async () => {
    // The same whole handler and actual registry, with only this observation
    // service entrance selected as a port. No Run state authority is issued.
    const createHandler = await httpHandlerWithStatePort();
    const registry = createEmbeddedHostRegistry(() => true);
    const host = {}, installation = {}, originals = {host, installation, generation: host};
    registry.registerPreparation(host, installation, host);
    let originalRequest, entered = 0;
    const prepare = installHttpRequestPreparation({requestPreparation() {return {};},
      beforeResultPublicationOperation(operation) {assert.equal(operation, 'status');},
      assertResultPublicationCurrent() {}}, registry, originals);
    const handler = createHandler({
      authenticate: () => 'original-principal', authorizeConnection: () => true,
      prepareRequest(operation, request) {originalRequest = request; return prepare(operation, request);},
      stateService: {observe(request) {
        assert.strictEqual(registry.originalSourceRequest(host, installation, host, request),
          originalRequest);
        assert.deepEqual(request.indexKey, originalRequest.ref);
        assert.equal(request.principalId, originalRequest.principalId);
        assert.equal(request.purpose, 'inspect');
        entered++;
        throw new Error('OriginalObservationBoundaryFailure');
      }},
    });
    await withServer(handler, async base => {
      const response = await fetch(`${base}/actql/client/0.1/status`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref}), signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 500);
      assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
      assert.equal(entered, 1);
    });
  });
