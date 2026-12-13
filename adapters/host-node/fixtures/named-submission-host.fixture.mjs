// Real fresh Host/Store/journals; only authentication and the lost response
// are controlled by this verification fixture. No external service is used.
import assert from 'node:assert/strict';
import {createHash, randomUUID} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:http';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import * as moon from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {canonicalJson} from '../../../packages/sdk/host-port.mjs';
import {createResultFactory} from '../../../packages/sdk/internal/result-read.mjs';
import {localSqliteFormat} from '../../store-local/local-sqlite-format.generated.mjs';
import {validNamedSubmissionAttempt} from '../../../packages/client-wire/index.mjs';

const input = JSON.parse(await new Promise(resolve => {
  let text = ''; process.stdin.setEncoding('utf8');
  process.stdin.on('data', bytes => {text += bytes;});
  process.stdin.once('end', () => resolve(text));
}));
const {root, phase, loseReply, refuseIndexWrite, contend, loseCommit, observeOriginal, validateNames} = input;
const keys = JSON.parse(await readFile(join(root, 'keys.json'), 'utf8'));
const principalId = userInfo().username;
let computes = 0, lost = false;
const originalRun = StatementSync.prototype.run;
const originalPrepare = DatabaseSync.prototype.prepare;
const originalExec = DatabaseSync.prototype.exec;
const inserts = new WeakMap();
let stagedName, refusals = 0;
if (refuseIndexWrite || loseCommit) {
  DatabaseSync.prototype.prepare = function (sql) {
    const statement = Reflect.apply(originalPrepare, this, [sql]);
    if (sql === localSqliteFormat.insertRecord || sql === localSqliteFormat.insertRecordIfAbsent) {
      inserts.set(statement, this);
    }
    return statement;
  };
  StatementSync.prototype.run = function (...args) {
    const database = inserts.get(this);
    const namespace = typeof args[0] === 'object' && args[0] !== null ? args[0]['?1'] : args[0];
    if (database !== undefined && namespace === 'client_submission_names') {
      if (refuseIndexWrite) {
        refusals++;
        throw new Error('FixtureNamedIndexWriteRefused');
      }
      stagedName = database;
    }
    return Reflect.apply(originalRun, this, args);
  };
  if (loseCommit) {
    DatabaseSync.prototype.exec = function (sql) {
      if (this === stagedName && sql === 'COMMIT' && refusals === 0) {
        refusals++;
        if (loseCommit === 'after') Reflect.apply(originalExec, this, [sql]);
        throw new Error('FixtureNamedCommitReplyLost');
      }
      return Reflect.apply(originalExec, this, [sql]);
    };
  }
}
const {openInstalledRemoteHttpHost} = await import('../embedded-local.mjs');
const host = await openInstalledRemoteHttpHost({directory: join(root, 'host'),
  authenticate: () => principalId, loopbackHttp: true,
  authorization: {
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'named-fixture', entries: [{entry_id: 'source-free-acceptance', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read', 'write']}, exclusions: []}]}),
    reviewers: [{keyId: 'fixture', reviewerId: 'fixture', principalId, publicKey: keys.publicKey}],
    reviewReaders: [principalId], hostKey: {keyId: 'fixture-host', privateKey: keys.privateKey},
    observe(name) {if (name === 'computed') computes++;},
  }});
const server = createServer((request, response) => {
  if (phase === 'first' && loseReply && !lost && request.url.endsWith('/submit-named-intent')) {
    lost = true;
    response.end = () => {response.destroy(); return response;};
  }
  return host.handler(request, response);
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const endpoint = `http://127.0.0.1:${server.address().port}/actql/client/0.1/`;
const connection = {mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []};
const post = async (operation, body, signal = AbortSignal.timeout(10000), expectSuccess = true) => {
  const response = await fetch(endpoint + operation, {method: 'POST',
    headers: {'content-type': 'application/json', authorization: 'Bearer fixture-owner'},
    body: JSON.stringify({connection, ...body}), signal});
  if (expectSuccess) assert.equal(response.status, 200, `${operation}: ${await (response.status === 200
    ? Promise.resolve('') : response.text())}`);
  return response;
};
const poll = async read => {
  for (let step = 0; step < 100; step++) {
    const result = await read();
    if (result !== undefined) return result;
    await new Promise(resolve => setTimeout(resolve, 20));
  }
  throw new Error('FixtureOriginalRunDidNotSettle');
};
try {
  const profile = await (await post('connect', {})).json();
  const program = {version: 'actql/0.1', id: 'named-source-free', stages: [{id: 's', inputs: {},
    steps: [{as: 'rows', values: {schema: {id: {type: 'number', nullable: false},
      label: {type: 'string', nullable: false}}, rows: [{id: 1, label: '猫'}]}}],
    results: {out: {from: 'rows', fields: ['id', 'label']}}}], results: {answer: {from: {stage: 's', result: 'out'}}}};
  const intent = {kind: 'program', input: program, parameters: null, readOnly: true};
  const intentCid = 'sha256:' + createHash('sha256').update(canonicalJson({
    version: 'actql-submitted-intent/0.1', intent}, {dataKeys: true})).digest('hex');
  const admitted = moon.clientSubmittedIntent(canonicalJson(intent, {dataKeys: true}), 1048576, 65536, 64);
  assert.ok(admitted); assert.equal(moon.clientSubmittedIntentCid(admitted), intentCid);
  const request = {...intent, connection, intentCid, requestName: 'persistent-public-name',
    submissionRef: {epoch: profile.submissionEpoch, nonce: randomUUID()},
    attemptRef: {operation: 'submit', attemptId: randomUUID()}};
  if (validateNames) {
    const badNames = ['', null, false, 'x'.repeat(257), '\u0000', '\ud800'];
    const refusals = [];
    for (const requestName of badNames) {
      const response = await post('submit-named-intent', {...request, requestName}, undefined, false);
      refusals.push({status: response.status, body: await response.json()});
    }
    const {requestName, ...submission} = request;
    const accepted = await (await post('submit-intent', submission)).json();
    assert.equal(accepted.kind, 'recorded');
    const original = accepted.outcome;
    assert.equal(original.kind, 'ready');
    const ref = original.admission.ref;
    await poll(async () => {
      const state = await (await post('status', {ref})).json();
      return state.status === 'succeeded' ? state : undefined;
    });
    const occupied = await post('submit-named-intent', {...request, attemptRef: {
      operation: 'submit', attemptId: randomUUID(),
    }}, undefined, false);
    const current = await (await post('lookup-submission', {submissionRef: request.submissionRef})).json();
    await writeFile(join(root, phase + '.json'), JSON.stringify({refusals, original, current, computes,
      occupied: {status: occupied.status, body: await occupied.json()}}), {flag: 'wx'});
  } else if (observeOriginal) {
    const saved = JSON.parse(await readFile(join(root, 'first.json'), 'utf8'));
    const outcome = await (await post('lookup-submission', {submissionRef: saved.request.submissionRef})).json();
    await writeFile(join(root, phase + '.json'), JSON.stringify({computes, outcome}), {flag: 'wx'});
  } else if (refuseIndexWrite || loseCommit) {
    const response = await post('submit-named-intent', request, undefined, false);
    const body = await response.json();
    await writeFile(join(root, phase + '.json'),
        JSON.stringify({status: response.status, body, computes, refusals, request}), {flag: 'wx'});
  } else if (contend) {
    const otherProfile = await (await post('connect', {})).json();
    const requests = [request, {...request, submissionRef: {epoch: otherProfile.submissionEpoch, nonce: randomUUID()},
      attemptRef: {operation: 'submit', attemptId: randomUUID()}}];
    const replies = await Promise.all(requests.map(async candidate => {
      const reply = await (await post('submit-named-intent', candidate)).json();
      assert.equal(validNamedSubmissionAttempt(reply, connection, candidate.requestName,
        candidate.submissionRef, intentCid, candidate.attemptRef), true);
      return reply;
    }));
    const reference = replies.find(reply => reply.outcome?.kind === 'ready')?.outcome.admission.ref;
    assert.ok(reference);
    await poll(async () => {
      const state = await (await post('status', {ref: reference})).json();
      return state.status === 'succeeded' ? state : undefined;
    });
    await writeFile(join(root, phase + '.json'), JSON.stringify({requests, replies, computes}), {flag: 'wx'});
  } else {
    await verifyNamedSubmission(request, profile, intentCid);
  }
} finally {
  server.closeAllConnections();
  await new Promise(resolve => server.close(resolve));
  try {await host.close();} finally {
    StatementSync.prototype.run = originalRun;
    DatabaseSync.prototype.prepare = originalPrepare;
    DatabaseSync.prototype.exec = originalExec;
  }
}

async function verifyNamedSubmission(request, profile, intentCid) {
  let answer, unknown = false;
  try {answer = await (await post('submit-named-intent', request)).json();}
  catch (error) {
    if (!(phase === 'first' && loseReply && lost && error instanceof TypeError)) throw error;
    unknown = true;
  }
  if (answer !== undefined) assert.equal(validNamedSubmissionAttempt(answer, connection, request.requestName,
    request.submissionRef, intentCid, request.attemptRef), true);
  const outcome = answer?.outcome ?? await poll(async () => {
    const value = await (await post('lookup-submission', {submissionRef: request.submissionRef})).json();
    return value.kind === 'ready' ? value : undefined;
  });
  assert.equal(outcome.kind, 'ready');
  const ref = outcome.admission.ref;
  const state = await poll(async () => {
    const value = await (await post('status', {ref})).json();
    return value.status === 'succeeded' ? value : undefined;
  });
  const plan = await (await post('run-plan', {ref, maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64})).json();
  assert.deepEqual(plan.run_ref, ref);
  // Consume the existing SDK reader, including the payload-end marker and
  // confirmed EOF. A successful JSONL payload is not the whole HTTP body.
  const activeReaders = new Set(), readerCleanups = new Set();
  const result = createResultFactory({ref, limits: profile.limits}, {
    runRequest: (operation, body, signal) => post(operation, {ref, ...body}, signal),
    responseValue: response => response.json(),
  }, {activeReaders, readerCleanups}, () => undefined)('answer');
  const rows = await result.all();
  assert.deepEqual(rows, [{id: 1, label: '猫'}]);
  assert.equal(activeReaders.size, 0);
  assert.equal(readerCleanups.size, 0);
  await writeFile(join(root, phase + '.json'), JSON.stringify({pid: process.pid, request,
    answer, outcome, state, plan, rows, computes, unknown, lost}, null, 2) + '\n', {flag: 'wx'});
}
