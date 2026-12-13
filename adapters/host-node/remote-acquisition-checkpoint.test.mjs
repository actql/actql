// Source authorization and Result delivery through a public HTTPS Host.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {Readable} from 'node:stream';
import {EventEmitter} from 'node:events';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import test, {after} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {machineCid} from '../../scripts/actql-spec-family.mjs';
import {openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {canonicalJson} from './local-account-config.mjs';

const repository = fileURLToPath(new URL('../../', import.meta.url));
const fixtureHostCapacityPolicy = Object.freeze(JSON.parse(await readFile(join(repository,
  'spec/local-check-environment.json'), 'utf8')).host_policy_profile.capacity);
const scratch = join(repository, '_build', 'remote-acquisition-checkpoint');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'remote.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'remote.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));
const program = await readFile(join(repository,
  'adapters/connectors/duckdb/node/examples/program.json'), 'utf8');
const owner = userInfo().username;
const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = key => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const {DuckDBInstance} = createRequire(join(repository,
  'adapters/connectors/duckdb/node/package.json'))('@duckdb/node-api');

// This checked environment is an independent test fixture, not extracted
// from another test's MoonBit source at runtime.
const sourceEnvironment = JSON.parse(await readFile(join(repository,
  'adapters/host-node/fixtures/query-amount-environment.json'), 'utf8'));
test('acquisition fixture retains its independently pinned identity', () => {
  const {evidence_bundle_cid: expected, ...body} = sourceEnvironment;
  assert.equal(machineCid(body), expected);
  assert.equal(expected,
    'sha256:568fd3a3c1f9fcca36ebe0e5471efa2dc09c6d07ef75f7d54833f82426aa1447');
});

const accountConfiguration = (outcome, operation, accountId) =>
  canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: accountId, entries: [{entry_id: `${accountId}-entry`,
      outcome, principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {any_of: [operation]},
      exclusions: []}]});

const hostAccountConfiguration = outcome => {
  const body = JSON.parse(accountConfiguration(outcome, 'write', 'host-account'));
  body.entries.push({entry_id: 'host-observation', outcome: 'allow',
    principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['result/b', 'result/c', 'run']},
    operation: {any_of: ['read']}, exclusions: []});
  return canonicalJson(body);
};

async function installedSource(root, readOutcome) {
  // Keep the generic checking fixture unchanged; this publication extends
  // the installed Host's selected base policy.
  const base = JSON.parse(await readFile(join(repository,
    'spec/local-check-environment.json'), 'utf8'));
  const environment = {...sourceEnvironment, host_policy_profile: base.host_policy_profile};
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = machineCid(environment);
  const database = join(root, 'records.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),' +
      '(2,20),(3,30)');
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
  const path = join(root, 'source-profile.json');
  const write = (outcome, target = {}) => writeFile(path, JSON.stringify({
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    version: 'actql-installed-duckdb-source/0.1',
    database, schema: 'main', table: 'records', ...target,
    sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: canonicalText(environment),
    accountConfigurationWire: accountConfiguration(outcome, 'read',
      'source-account'),
  }));
  await write(readOutcome);
  return {path, write};
}

const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal'],
  ['reader-token', 'reader-principal']]);

async function acquiringHost(t, {readOutcome = 'delegate',
  runOutcome = 'allow', extra = {}, directory, profile} = {}) {
  const root = directory ?? await mkdtemp(join(scratch, 'host-'));
  const source = profile ?? await installedSource(root, readOutcome);
  const steps = [];
  const authorization = {
      accountConfiguration: hostAccountConfiguration(runOutcome),
      reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
        principalId: 'reviewer-principal',
        publicKey: pem(reviewerKeys.publicKey)}],
      reviewReaders: ['reader-principal'],
      hostKey: {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)},
      // Well below the Host default (60 s) and long enough for one resume
      // step on a loaded machine; a test of a lapsed claim sets its own.
      leaseMs: 10_000,
      ...extra,
      faultInjection: async (name, detail) => {
        steps.push(name);
        await extra.faultInjection?.(name, detail);
      },
    };
  const host = await openInstalledRemoteHttpHost({
    directory: join(root, 'state'),
    authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')),
    sourceProfilePath: source.path, authorization,
    hostCapacityPolicy: fixtureHostCapacityPolicy,
  });
  const closeOriginalHost = () => host.close().catch(error => {
    t.diagnostic(JSON.stringify({phase: 'close_host', code: error.code,
      owners: error.cleanupErrors?.map(({owner, error: failure}) => ({owner,
        code: failure.code,
        message: /^[A-Za-z][A-Za-z0-9_ ]{0,100}$/u.test(failure.message ?? '')
          ? failure.message : undefined,
        frames: failure.stack?.split('\n').slice(1, 4)}))}));
    throw error;
  });
  const server = createServer({key: tlsKey, cert: tlsCertificate},
    (request, response) => host.handler(request, response));
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  let closed = false;
  const close = async () => {
    if (closed) return;
    closed = true;
    server.closeAllConnections?.();
    await new Promise(resolve => server.close(resolve));
    await closeOriginalHost();
  };
  t.after(async () => {
    await close();
    if (directory === undefined) await rm(root, {recursive: true, force: true});
  });
  const endpoint = `https://127.0.0.1:${server.address().port}/`;
  const as = token => connect({mode: 'remote', endpoint, token, durability: 'durable'});
  return {root, close, source, as, handler: (request, response) => host.handler(request, response),
    diagnose: () => ({steps: steps.slice(-30)}),
    count: name => steps.filter(item => item === name).length};
}

// On a timeout, `describe` records what the Host had reached, so a slow or
// stuck resume can be told apart.
async function waitFor(check, describe) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  const detail = describe === undefined ? undefined : await describe();
  throw Object.assign(new Error(detail === undefined ? 'Timeout'
    : `Timeout ${JSON.stringify(detail)}`), {detail});
}

test('A1: an allowed read runs; a denied read acquires nothing', async t => {
  const allowed = await acquiringHost(t, {readOutcome: 'allow'});
  const client = await allowed.as('owner-token');
  const submissionRef = client.newSubmission({nonce: 'allow-a'});
  const execution = await client.startSource(program, {format: 'json', submissionRef,
    parameters: {minimum: 1}});
  assert.equal((await execution.wait()).status, 'succeeded');
  const original = await client.lookupSubmission(submissionRef);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.submissionRef, submissionRef);
  assert.deepEqual(original.admission.ref, execution.ref);
  const attached = await client.attach(original.admission.ref);
  assert.deepEqual((await attached.result('b').all()).map(row => row.id).sort(), [2, 3, 3]);
  assert.deepEqual((await attached.result('c').all()).map(row => row.id).sort(), [3, 3]);
  assert.equal(allowed.count('acquisition_started'), 1);
  assert.deepEqual((await (await allowed.as('reviewer-token')).checkpoints())
    .items, []);
  const denied = await acquiringHost(t, {readOutcome: 'deny'});
  const deniedClient = await denied.as('owner-token');
  const deniedRef = deniedClient.newSubmission({nonce: 'deny-a'});
  let refusal;
  await assert.rejects(deniedClient.startSource(program, {format: 'json', submissionRef: deniedRef,
    parameters: {minimum: 1}}), error => {
    assert.equal(error.code, 'SubmissionPreparationFailed');
    refusal = getSubmissionOutcome(error);
    assert.equal(refusal.kind, 'preparation_failed');
    assert.deepEqual(refusal.submissionRef, deniedRef);
    assert.equal(refusal.problem.code, 'ACTQL_E_ACCOUNT_DENIED');
    return true;
  });
  assert.equal(denied.count('dispatch_reserved'), 0);
  assert.equal(denied.count('acquisition_started'), 0);
  assert.deepEqual(await deniedClient.lookupSubmission(deniedRef), refusal);
});

test('a delegated Source read refuses the current submission before acquiring rows', async t => {
  const host = await acquiringHost(t);
  const owner = await host.as('owner-token');
  const submissionRef = owner.newSubmission({nonce: 'source-delegate'});
  let refused;
  await assert.rejects(owner.startSource(program, {format: 'json', submissionRef,
    parameters: {minimum: 1}}), error => {
    assert.equal(error.code, 'SubmissionPreparationFailed');
    refused = getSubmissionOutcome(error);
    assert.equal(refused.kind, 'preparation_failed');
    assert.deepEqual(refused.submissionRef, submissionRef);
    assert.equal(refused.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
    return true;
  });
  async function assertRefusedWithoutRead(host, owner) {
    assert.deepEqual(await owner.lookupSubmission(submissionRef), refused);
    const reviewer = await host.as('reviewer-token');
    try {
      assert.deepEqual((await reviewer.checkpoints()).items, []);
    } finally {
      await reviewer.close();
    }
    assert.equal(host.count('dispatch_reserved'), 0);
    assert.equal(host.count('acquisition_started'), 0);
  }
  await assertRefusedWithoutRead(host, owner);
  await owner.close();
  await host.close();

  const reopened = await acquiringHost(t, {directory: host.root, profile: host.source});
  const coldOwner = await reopened.as('owner-token');
  try {
    await assertRefusedWithoutRead(reopened, coldOwner);
  } finally {
    await coldOwner.close();
    await reopened.close();
  }
});

test('A2: a delegated read is permitted or rejected at once by the Host',
  async t => {
    let answer = 'permit';
    const host = await acquiringHost(t, {extra: {
      decide: view => ({decision: answer, subject: view.subject,
        authority: 'host-policy'}),
      answeringAuthorities: ['host-policy']}});
    const client = await host.as('owner-token');
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'permit-a'}), parameters: {minimum: 1}});
    assert.equal((await execution.wait()).status, 'succeeded');
    answer = 'reject';
    const rejectedRef = client.newSubmission({nonce: 'reject-a'});
    await assert.rejects(client.startSource(program, {format: 'json', submissionRef: rejectedRef,
      parameters: {minimum: 1}}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      const outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'preparation_failed');
      assert.deepEqual(outcome.submissionRef, rejectedRef);
      assert.equal(outcome.problem.code, 'ACTQL_E_DELEGATION_REJECTED');
      return true;
    });
    assert.equal(host.count('acquisition_started'), 1);
  });

// A Result read records its delivery attempt only after the response ends.
// With that end held, the Host's close must wait for the read, refuse a new
// request, and complete once the read has recorded its attempt.
test('Remote Host close waits for a read recording its delivery attempt',
  async t => {
    const directory = await mkdtemp(join(scratch, 'close-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const host = await acquiringHost(t, {directory, readOutcome: 'allow'});
    const client = await host.as('owner-token');
    const submissionRef = client.newSubmission({nonce: 'close-a'});
    const execution = await client.startSource(program, {format: 'json', submissionRef,
      parameters: {minimum: 1}});
    await waitFor(async () => (await execution.wait()).status ===
      'succeeded', host.diagnose);
    // The exact connection this Client sends, reused by a raw request.
    let connection;
    const real = globalThis.fetch;
    globalThis.fetch = async (url, init) => {
      connection ??= JSON.parse(init.body).connection;
      return real(url, init);
    };
    try { await client.lookupSubmission(submissionRef); }
    finally { globalThis.fetch = real; }
    const raw = (operation, body) => Object.assign(Readable.from([
      Buffer.from(JSON.stringify({connection, ...body}))], {objectMode: false}), {
      method: 'POST', url: `/actql/client/0.1/${operation}`,
      headers: {'content-type': 'application/json',
        authorization: 'Bearer owner-token'}});
    // A response that accepts every byte but holds its end.
    const response = () => {
      const sent = Object.assign(new EventEmitter(),
        {status: undefined, chunks: [], release: undefined});
      sent.on('error', error => {sent.failure = error;});
      return Object.assign(sent, {
        destroyed: false, writableEnded: false, headersSent: false,
        writeHead(status) { sent.status = status; sent.headersSent = true; },
        write(bytes, done) { sent.chunks.push(Buffer.from(bytes)); done?.();return true; },
        end(bytes, done) {
          if (typeof bytes === 'function') [bytes, done] = [undefined, bytes];
          if (bytes !== undefined) sent.chunks.push(Buffer.from(bytes));
          sent.writableEnded = true;
          sent.release = done ?? (() => {});
        },
        destroy(error) {
          sent.destroyed = true;
          if (error !== undefined) sent.emit('error', error);
          sent.emit('close');
        },
      });
    };
    const held = response();
    const reading = host.handler(raw('read', {ref: execution.ref,
      resultName: 'b', format: 'jsonl', attemptId: 'close-read-a'}), held);
    await waitFor(async () => {
      if (held.failure !== undefined) throw held.failure;
      return held.release !== undefined;
    }, host.diagnose);
    assert.equal(held.status, 200, Buffer.concat(held.chunks).toString());
    assert.ok(Buffer.concat(held.chunks).length > 0);
    let closed = false;
    const closing = host.close().then(() => { closed = true; });
    await new Promise(resolve => setTimeout(resolve, 500));
    assert.equal(closed, false);
    // While closing, a new request is refused before it touches the Store.
    const late = response();
    await host.handler(raw('lookup-submission', {submissionRef}), late);
    assert.equal(late.status, 503);
    assert.deepEqual(JSON.parse(Buffer.concat(late.chunks).toString()),
      {code: 'ClientHostClosing'});
    held.release();
    await reading;
    await closing;
    assert.equal(closed, true);
    // The attempt was recorded before the Store closed.
    const reopened = await acquiringHost(t, {directory,
      profile: host.source});
    const attempt = await (await (await reopened.as('owner-token'))
      .attach(execution.ref)).result('b').deliveryAttempt('close-read-a');
    assert.equal(attempt.record?.state, 'succeeded');
    await reopened.close();
  });
