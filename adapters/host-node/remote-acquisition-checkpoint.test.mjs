import {writeSyntheticHistoricalHeldQuery} from '../../scripts/fixtures/synthetic-historical-held-query.mjs';
// Synthetic historical-format recovery: a Program that reads the installed DuckDB source, through the
// public Client and a real Remote Host. The source's own account decides the
// Host-resolved read tuple before any Run or provider I/O; a delegated read
// is held, answered later and resumed by the Host to a Named Result.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {mkdir, mkdtemp, readdir, readFile, rm, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {Readable} from 'node:stream';
import {EventEmitter} from 'node:events';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {realpathSync} from 'node:fs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';
import test, {after} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, getSubmissionOutcome, RequestHeld} from '../../packages/sdk/index.mjs';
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
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: bytes => sign(null, bytes, reviewerKeys.privateKey)};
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

const historicalQueryWriters = new WeakMap();
const historicalQueries = new WeakMap();

async function acquiringHost(t, {readOutcome = 'delegate',
  runOutcome = 'allow', extra = {}, directory, profile, historicalPreparation = false} = {}) {
  const root = directory ?? await mkdtemp(join(scratch, 'host-'));
  const source = profile ?? await installedSource(root, readOutcome);
  // The fixture seeds historical originals. Observe the reopened Host's
  // actual access to those journals before reading any of their facts.
  const state = join(realpathSync(root), 'state');
  let readCheckpoints, readRequests;
  const steps = [], resumeFailures = [];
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
      ...(historicalPreparation ? {sweepPage: 100} : {}),
      faultInjection: async (name, detail) => {
        steps.push(name);
        if (name === 'resume_failed' && /^[A-Za-z][A-Za-z0-9_]{0,100}$/u.test(detail?.code ?? '')) {
          resumeFailures.push(detail.code);
        }
        await extra.faultInjection?.(name, detail);
      },
    };
  const openHost = () => {
    readCheckpoints = observeHostSqlite(t, path =>
      path === join(state, 'checkpoints', 'journal', 'checkpoint-journal.sqlite3'));
    readRequests = observeHostSqlite(t, path =>
      path === join(state, 'requests', 'client-requests.sqlite3'));
    return openInstalledRemoteHttpHost({
      directory: join(root, 'state'),
      authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')),
      sourceProfilePath: source.path, authorization,
      hostCapacityPolicy: fixtureHostCapacityPolicy,
    });
  };
  let host = await openHost();
  const closeOriginalHost = () => host.close().catch(error => {
    t.diagnostic(JSON.stringify({phase: 'close_host', code: error.code,
      owners: error.cleanupErrors?.map(({owner, error: failure}) => ({owner,
        code: failure.code,
        message: /^[A-Za-z][A-Za-z0-9_ ]{0,100}$/u.test(failure.message ?? '')
          ? failure.message : undefined,
        frames: failure.stack?.split('\n').slice(1, 4)}))}));
    throw error;
  });
  const seedHistorical = async (requestId, {runHeld, requirementMaxRows} = {}) => {
    await closeOriginalHost();
    const original = await writeSyntheticHistoricalHeldQuery({directory: join(root, 'state'), document: program,
      requestId, authorization, sourceProfile: JSON.parse(await readFile(source.path, 'utf8')),
      runtimeRootUrl: new URL('../../', import.meta.url), runHeld,
      hostCapacityPolicy: fixtureHostCapacityPolicy, requirementMaxRows});
    await writeFile(join(root, 'synthetic-original.json'), JSON.stringify(original), {flag: 'wx', mode: 0o600});
    host = await openHost();
  };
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
  const as = async token => {
    const client = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
    if (historicalPreparation && token === 'owner-token') {
      historicalQueryWriters.set(client, seedHistorical);
      historicalQueries.set(client, {root, readRequests: read => readRequests(read)});
    }
    return client;
  };
  return {root, steps, resumeFailures, close, source, as, handler: (request, response) => host.handler(request, response),
    diagnose: () => journalState(readCheckpoints, steps),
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

// The Checkpoint journal and Host progress of one Host directory.
function journalState(readCheckpoints, steps) {
  return readCheckpoints(prepare => {
    const rows = sql => prepare(sql).all().map(row => ({...row}));
    return {
      now: Date.now(),
      preparations: rows(`SELECT prepare_attempt_id, status, end_reason,
        cancel_requested, checkpoint_cid FROM preparations`),
      checkpoints: rows(`SELECT checkpoint_id, prepare_attempt_id,
        expires_at, closure, closed_at FROM checkpoints`),
      intents: rows(`SELECT prepare_attempt_id, state, generation,
        claimant, lease_expires_ms, outcome_status, completed_at
        FROM resume_intents`),
      steps: steps.slice(-30),
    };
  });
}
// Synthetic historical-format originals are seeded while every Host owner
// is closed, then admitted by a newly opened ordinary public Host. This does
// not claim that new epoch-bound submissions support preparation waits.
async function held(client, requestId, original = {}) {
  const seed = historicalQueryWriters.get(client);
  assert.equal(typeof seed, 'function');
  await seed(requestId, original);
  const lookup = await client.lookupRequest(requestId);
  assert.equal(lookup.kind, 'held');
  assert.equal(lookup.state, 'waiting_checkpoint');
  assert.equal(Object.hasOwn(lookup, 'ref'), false);
  return lookup;
}
// The independent expectation: rows of `records` with amount >= minimum
// (1): ids 3, 2, 3 for `b`, and those with id >= 3 for `c`.
async function assertResults(client, requestId, describe) {
  const found = await waitFor(async () => {
    const lookup = await client.lookupRequest(requestId);
    return lookup.kind === 'found' || lookup.state === 'ended' ? lookup : undefined;
  }, describe);
  assert.equal(found.kind, 'found', found.terminalErrorCode ?? found.endReason);
  const execution = await client.attach(found.ref);
  const state = await waitFor(async () => {
    const current = await execution.wait();
    return ['succeeded', 'failed', 'cancelled'].includes(current.status)
      ? current : undefined;
  }, describe);
  assert.equal(state.status, 'succeeded');
  const {root, readRequests} = historicalQueries.get(client);
  const original = JSON.parse(await readFile(join(root, 'synthetic-original.json'), 'utf8'));
  assert.equal(original.requestId, requestId);
  assert.equal(found.ref.authorityScopeCid, original.authorityScopeCid);
  readRequests(prepare => {
    const rows = prepare(`SELECT caller_request_id, logical_request_scope_cid,
      intent_fingerprint_cid, program_definition_cid, parameter_values_cid,
      caller_input_intent_cid, run_definition_cid, physical_start_reserved FROM client_requests`).all();
    assert.deepEqual(rows.map(row => ({...row})), [{caller_request_id: requestId,
      logical_request_scope_cid: original.logicalRequestScopeCid,
      intent_fingerprint_cid: original.intentFingerprintCid,
      program_definition_cid: original.programDefinitionCid,
      parameter_values_cid: original.parameterValuesCid,
      caller_input_intent_cid: original.callerInputIntentCid,
      run_definition_cid: found.ref.runDefinitionCid, physical_start_reserved: 1}]);
    assert.equal(prepare('SELECT COUNT(*) AS n FROM client_submitted_intents').get().n, 0);
  });
  assert.deepEqual((await execution.result('b').all()).map(row => row.id)
    .sort(), [2, 3, 3]);
  assert.deepEqual((await execution.result('c').all()).map(row => row.id)
    .sort(), [3, 3]);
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

// Remove the following historical preparation tests with the legacy Journal.
// Open that Journal from the first start, including when a test reopens its root.
function historicalAcquiringHost(t, options) {
  return acquiringHost(t, {...options, historicalPreparation: true});
}

test('A3: a held read is reviewed, answered and resumed to its Results',
  async t => {
    const host = await historicalAcquiringHost(t);
    const client = await host.as('owner-token');
    const reviewer = await host.as('reviewer-token');
    const reader = await host.as('reader-token');
    const hold = await held(client, 'held-a');
    assert.equal(hold.checkpoint.kind, 'read_access');
    assert.equal(host.count('dispatch_reserved'), 0);
    assert.equal(host.count('acquisition_started'), 0);
    const {items: [summary]} = await reviewer.checkpoints();
    assert.equal(summary.kind, 'read_access');
    assert.equal(summary.requiredArtifact.type, 'read_scope');
    const {checkpoints, preparations} = host.diagnose();
    const durable = checkpoints.filter(row => row.checkpoint_id === summary.checkpointId);
    assert.equal(durable.length, 1);
    assert.equal(durable[0].closure, 'open');
    assert.equal(durable[0].closed_at, '');
    assert.ok(preparations.some(row => row.prepare_attempt_id === durable[0].prepare_attempt_id));
    const review = JSON.parse(new TextDecoder().decode(
      (await reader.reviewCheckpoint(summary)).bytes));
    assert.deepEqual(review.displayed_scope.read_tuple,
      {connection: 'local-database', operation: 'read',
        resource: join(host.root, 'records.duckdb')});
    assert.equal(review.displayed_scope.source.sourceRef,
      'connector://crm/main/r#v');
    await reviewer.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer});
    await assertResults(client, 'held-a');
    assert.equal(host.count('acquisition_started'), 1);
    assert.equal(host.count('acquisition_completed'), 1);
  });

test('A3: a held read survives a Host restart and resumes by itself',
  async t => {
    const directory = await mkdtemp(join(scratch, 'restart-'));
    const first = await historicalAcquiringHost(t, {directory,
      extra: {resumeAfterAnswer: false}});
    const client = await first.as('owner-token');
    const reviewer = await first.as('reviewer-token');
    await held(client, 'restart-a');
    const {items: [summary]} = await reviewer.checkpoints();
    await reviewer.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer});
    assert.equal(first.count('acquisition_started'), 0);
    await first.close();
    const second = await historicalAcquiringHost(t, {directory,
      profile: first.source});
    t.after(() => rm(directory, {recursive: true, force: true}));
    await assertResults(await second.as('owner-token'), 'restart-a');
    assert.equal(second.count('acquisition_started'), 1);
  });

test('A3: a Read approved for the former 100-row requirement stays held after restart',
  async t => {
    const directory = await mkdtemp(join(scratch, 'old-query-scope-'));
    const first = await historicalAcquiringHost(t, {directory,
      extra: {resumeAfterAnswer: false}});
    const owner = await first.as('owner-token');
    const reviewer = await first.as('reviewer-token');
    await held(owner, 'former-scope', {requirementMaxRows: 100});
    const {items: [summary]} = await reviewer.checkpoints();
    await reviewer.resolveCheckpoints([{checkpoint: summary, decision: 'approved'}], {signer});
    assert.equal(first.count('acquisition_started'), 0);
    await first.close();

    const restarted = await historicalAcquiringHost(t, {directory, profile: first.source});
    t.after(() => rm(directory, {recursive: true, force: true}));
    const client = await restarted.as('owner-token');
    const observed = await waitFor(async () => {
      const lookup = await client.lookupRequest('former-scope');
      return lookup.state === 'ended' || lookup.kind === 'found' ? lookup : undefined;
    }, restarted.diagnose);
    assert.equal(observed.kind, 'held');
    assert.equal(observed.state, 'ended');
    assert.equal(Object.hasOwn(observed, 'ref'), false);
    assert.equal(restarted.count('acquisition_started'), 0);
    assert.equal(restarted.count('acquisition_completed'), 0);
  });

test('A5: an expired read approval or a changed source account acquires nothing',
  async t => {
    const expired = await historicalAcquiringHost(t, {extra: {
      checkpointTtlMs: 8000, resumeAfterAnswer: false}});
    const client = await expired.as('owner-token');
    const reviewer = await expired.as('reviewer-token');
    await held(client, 'expired-a');
    const {items: [summary]} = await reviewer.checkpoints();
    await reviewer.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer});
    await new Promise(resolve => setTimeout(resolve,
      Math.max(0, Date.parse(summary.expiresAt) + 300 - Date.now())));
    const directory = expired.root;
    await expired.close();
    const restarted = await historicalAcquiringHost(t, {directory,
      profile: expired.source});
    const owner2 = await restarted.as('owner-token');
    await waitFor(async () => (await owner2.lookupRequest('expired-a'))
      .state === 'ended');
    assert.equal(restarted.count('acquisition_started'), 0);
    await restarted.close();
    // The source account changed to deny while a read waited: the held
    // request ends at revalidation and nothing is acquired.
    const changing = await historicalAcquiringHost(t, {extra: {
      resumeAfterAnswer: false}});
    const owner3 = await changing.as('owner-token');
    const reviewer3 = await changing.as('reviewer-token');
    await held(owner3, 'changed-a');
    const {items: [changedSummary]} = await reviewer3.checkpoints();
    await reviewer3.resolveCheckpoints([{checkpoint: changedSummary,
      decision: 'approved'}], {signer});
    const changedDirectory = changing.root;
    await changing.close();
    await changing.source.write('deny');
    const after = await historicalAcquiringHost(t, {directory: changedDirectory,
      profile: changing.source});
    const owner4 = await after.as('owner-token');
    const ended = await waitFor(async () => {
      const lookup = await owner4.lookupRequest('changed-a');
      return lookup.state === 'ended' ? lookup : undefined;
    });
    assert.equal(ended.endReason, 'revalidation_failed');
    assert.equal(after.count('acquisition_started'), 0);
    await after.close();
  });

test('A3: Run acceptance and the read are held and answered in turn',
  async t => {
    const host = await historicalAcquiringHost(t, {runOutcome: 'delegate'});
    const client = await host.as('owner-token');
    const reviewer = await host.as('reviewer-token');
    const first = await held(client, 'both-a');
    assert.equal(first.checkpoint.kind, 'run_scope');
    const {items: [acceptance]} = await reviewer.checkpoints();
    await reviewer.resolveCheckpoints([{checkpoint: acceptance,
      decision: 'approved'}], {signer});
    // After Run acceptance the read is decided and held next.
    const read = await waitFor(async () => {
      const {items} = await reviewer.checkpoints();
      return items.find(item => item.kind === 'read_access');
    }, host.diagnose);
    assert.equal(host.count('acquisition_started'), 0);
    await reviewer.resolveCheckpoints([{checkpoint: read,
      decision: 'approved'}], {signer});
    await assertResults(client, 'both-a', host.diagnose);
    assert.equal(host.count('acquisition_started'), 1);
  });

test('A3: an approved read never reads a different physical target',
  async t => {
    for (const [name, change, setup] of [
      ['table', {table: 'other_records'},
        'CREATE TABLE other_records(id DOUBLE, amount DOUBLE); ' +
        'INSERT INTO other_records VALUES (99,30)'],
      ['schema', {schema: 'other'},
        'CREATE SCHEMA other; ' +
        'CREATE TABLE other.records(id DOUBLE, amount DOUBLE); ' +
        'INSERT INTO other.records VALUES (99,30)'],
    ]) {
      const directory = await mkdtemp(join(scratch, `target-${name}-`));
      t.after(() => rm(directory, {recursive: true, force: true}));
      const first = await historicalAcquiringHost(t, {directory,
        extra: {resumeAfterAnswer: false}});
      const client = await first.as('owner-token');
      const reviewer = await first.as('reviewer-token');
      await held(client, `target-${name}`);
      const {items: [summary]} = await reviewer.checkpoints();
      const review = JSON.parse(new TextDecoder().decode((await (await first
        .as('reader-token')).reviewCheckpoint(summary)).bytes));
      const database = join(directory, 'records.duckdb');
      const hex = name => Buffer.from(name, 'utf8').toString('hex');
      assert.deepEqual(review.displayed_scope.physical_binding, {
        version: 'actql-installed-duckdb-target/0.1',
        database, schema: 'main', table: 'records',
        utf8_hex: {database: hex(database), schema: hex('main'),
          table: hex('records')}});
      await reviewer.resolveCheckpoints([{checkpoint: summary,
        decision: 'approved'}], {signer});
      await first.close();
      // The Host's source profile now resolves the same checked source to
      // another schema or table holding other rows.
      const instance = await DuckDBInstance.create(join(directory,
        'records.duckdb'));
      const connection = await instance.connect();
      try { await connection.run(setup); }
      finally {
        connection.closeSync();
        instance.closeSync();
      }
      await first.source.write('delegate', change);
      const second = await historicalAcquiringHost(t, {directory,
        profile: first.source});
      const owner2 = await second.as('owner-token');
      const ended = await waitFor(async () => {
        const lookup = await owner2.lookupRequest(`target-${name}`);
        return lookup.state === 'ended' ? lookup : undefined;
      });
      assert.equal(ended.kind, 'held', name);
      assert.equal(second.count('dispatch_reserved'), 0, name);
      assert.equal(second.count('acquisition_started'), 0, name);
      await second.close();
    }
  });

// Run acceptance and the read, each answered at once by the Host or later
// by a reviewer. `permit` reaches the Results with one read; `reject`
// ends with no protected read.
test('A2: Run acceptance and the read combine immediate and later answers',
  async t => {
    for (const [name, preparation, acquisition, expected] of [
      ['run-later-read-permit', 'defer', 'permit', 'result'],
      ['run-later-read-reject', 'defer', 'reject', 'ended'],
      ['run-permit-read-later', 'permit', 'defer', 'result'],
      ['run-later-read-later', 'defer', 'defer', 'result'],
    ]) {
      const host = await historicalAcquiringHost(t, {runOutcome: 'delegate', extra: {
        decide: view => ({decision: view.boundary === 'acquisition'
          ? acquisition : preparation, subject: view.subject,
        authority: 'host-policy'}),
        answeringAuthorities: ['host-policy', 'reviewer']}});
      const client = await host.as('owner-token');
      const reviewer = await host.as('reviewer-token');
      const approve = async kind => {
        const checkpoint = await waitFor(async () => {
          const {items} = await reviewer.checkpoints();
          return items.find(item => item.kind === kind);
        }, host.diagnose);
        assert.equal(host.count('acquisition_started'), 0, name);
        await reviewer.resolveCheckpoints([{checkpoint,
          decision: 'approved'}], {signer});
      };
      const first = await held(client, name, {runHeld: preparation === 'defer'});
      assert.equal(first.checkpoint.kind,
        preparation === 'defer' ? 'run_scope' : 'read_access', name);
      if (preparation === 'defer') await approve('run_scope');
      if (acquisition === 'defer') await approve('read_access');
      if (expected === 'result') {
        await assertResults(client, name, host.diagnose);
        assert.equal(host.count('acquisition_started'), 1, name);
      } else {
        await waitFor(async () =>
          (await client.lookupRequest(name)).state === 'ended',
        host.diagnose);
        assert.equal(host.count('dispatch_reserved'), 0, name);
        assert.equal(host.count('acquisition_started'), 0, name);
      }
    }
  });

// The private evidence states of every held attempt of one Host directory.
async function holdingStates(root) {
  const ledgers = join(root, 'state', 'checkpoints', 'attempts');
  const states = [];
  for (const file of (await readdir(ledgers)).filter(name =>
    name.endsWith('.json'))) {
    const ledger = JSON.parse(await readFile(join(ledgers, file), 'utf8'));
    for (const item of ledger.holdings.filter(item => item.name !== 'invocation_request')) {
      states.push(item.state);
      if (item.state === 'retired') await assert.rejects(stat(join(root,
        'state/checkpoints/private-store/physical-holdings', `${item.holding_cid.slice(7)}.json`)),
      {code: 'ENOENT'});
    }
  }
  return [...new Set(states)];
}

test('A4/A7: a held read keeps separate review rights and one answer',
  async t => {
    const host = await historicalAcquiringHost(t);
    const client = await host.as('owner-token');
    const reviewer = await host.as('reviewer-token');
    const reader = await host.as('reader-token');
    await held(client, 'answers-a');
    const {items: [summary]} = await reviewer.checkpoints();
    assert.equal(summary.kind, 'read_access');
    // A7: only review readers read the body, within its bound; an aborted
    // read is not a cancellation; a reader cannot answer.
    for (const [who, target, options, code] of [
      [reviewer, summary, {}, 'CheckpointReviewDenied'],
      [client, summary, {}, 'CheckpointReviewDenied'],
      [reader, `sha256:${'0'.repeat(64)}`, {}, 'CheckpointReviewDenied'],
      [reader, summary, {maxBytes: 16}, 'CheckpointReviewTooLarge'],
    ]) {
      await assert.rejects(who.reviewCheckpoint(target, options), {code});
    }
    const controller = new AbortController();
    controller.abort();
    await assert.rejects(reader.reviewCheckpoint(summary,
      {signal: controller.signal}));
    assert.equal((await client.lookupRequest('answers-a')).state,
      'waiting_checkpoint');
    await assert.rejects(reader.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer}), {code: 'CheckpointAnswerDenied'});
    assert.equal(host.count('acquisition_started'), 0);
    // A4: the first reply is lost; the identical signed answer is resent
    // and matched; a contradicting answer cannot replace it.
    const real = globalThis.fetch;
    let dropped = false;
    globalThis.fetch = async (url, init) => {
      const response = await real(url, init);
      if (!dropped && String(url).endsWith('/resolve')) {
        dropped = true;
        await response.body?.cancel();
        throw new TypeError('reply lost');
      }
      return response;
    };
    let lost;
    try {
      await reviewer.resolveCheckpoints([{checkpoint: summary,
        decision: 'approved'}], {signer});
    } catch (error) { lost = error; }
    finally { globalThis.fetch = real; }
    assert.equal(lost?.code, 'ResolutionUnknown');
    const resent = await reviewer.resolveCheckpoints(lost.signed);
    assert.deepEqual(resent.results.map(item => item.status), ['duplicate']);
    const contradicted = await reviewer.resolveCheckpoints([{
      checkpoint: summary, decision: 'rejected'}], {signer});
    assert.deepEqual(contradicted.results.map(item => item.status),
      ['conflicting']);
    await assertResults(client, 'answers-a');
    assert.equal(host.count('acquisition_started'), 1);
  });

test('A8: held read evidence is kept while needed and released after',
  async t => {
    // Run acceptance and then the read are held: the evidence stays held
    // through both answers and is released once the Run is terminal.
    const chain = await historicalAcquiringHost(t, {runOutcome: 'delegate'});
    const client = await chain.as('owner-token');
    const reviewer = await chain.as('reviewer-token');
    await held(client, 'retain-a');
    const answer = async kind => {
      const checkpoint = await waitFor(async () => {
        const {items} = await reviewer.checkpoints();
        return items.find(item => item.kind === kind);
      }, chain.diagnose);
      assert.deepEqual(await holdingStates(chain.root), ['held'], kind);
      await reviewer.resolveCheckpoints([{checkpoint,
        decision: 'approved'}], {signer});
    };
    await answer('run_scope');
    await answer('read_access');
    await assertResults(client, 'retain-a', chain.diagnose);
    await waitFor(async () => {
      const states = await holdingStates(chain.root);
      return states.length === 1 && states[0] === 'retired';
    }, chain.diagnose);
    // A read hold cancelled by its owner releases its evidence and never
    // reads.
    const cancelled = await historicalAcquiringHost(t);
    const owner2 = await cancelled.as('owner-token');
    await held(owner2, 'retain-b');
    assert.deepEqual(await holdingStates(cancelled.root), ['held']);
    assert.equal((await owner2.cancelRequest('retain-b')).kind, 'accepted');
    await waitFor(async () =>
      (await owner2.lookupRequest('retain-b')).state === 'ended');
    await waitFor(async () => {
      const states = await holdingStates(cancelled.root);
      return states.length === 1 && states[0] === 'retired';
    });
    assert.equal(cancelled.count('acquisition_started'), 0);
  });

// Physical names are compared exactly: a table named with a combining
// accent and one with the precomposed letter are different tables for the
// database, though ActQL's logical text treats them as the same.
test('A3: an approved read binds the exact physical name, not its NFC form',
  async t => {
    const decomposed = 'rec_e\u0301';
    const composed = 'rec_\u00e9';
    assert.equal(decomposed.normalize('NFC'), composed);
    for (const [name, target, expected] of [
      ['same', decomposed, 'result'],
      ['composed', composed, 'ended'],
    ]) {
      const directory = await mkdtemp(join(scratch, `unicode-${name}-`));
      t.after(() => rm(directory, {recursive: true, force: true}));
      const source = await installedSource(directory, 'delegate');
      const instance = await DuckDBInstance.create(join(directory,
        'records.duckdb'));
      const connection = await instance.connect();
      try {
        await connection.run(`CREATE TABLE "${decomposed}" AS ` +
          'SELECT * FROM records');
        await connection.run(`CREATE TABLE "${composed}"` +
          '(id DOUBLE, amount DOUBLE)');
        await connection.run(`INSERT INTO "${composed}" VALUES (99,30)`);
      } finally {
        connection.closeSync();
        instance.closeSync();
      }
      await source.write('delegate', {table: decomposed});
      const first = await historicalAcquiringHost(t, {directory, profile: source,
        extra: {resumeAfterAnswer: false}});
      const client = await first.as('owner-token');
      const reviewer = await first.as('reviewer-token');
      await held(client, `unicode-${name}`);
      const {items: [summary]} = await reviewer.checkpoints();
      await reviewer.resolveCheckpoints([{checkpoint: summary,
        decision: 'approved'}], {signer});
      await first.close();
      await source.write('delegate', {table: target});
      const second = await historicalAcquiringHost(t, {directory, profile: source});
      const owner2 = await second.as('owner-token');
      if (expected === 'result') {
        await assertResults(owner2, `unicode-${name}`, async () => {
          const lookup = await owner2.lookupRequest(`unicode-${name}`);
          return {kind: lookup.kind, state: lookup.state, endReason: lookup.endReason,
            failures: second.resumeFailures, steps: second.steps.slice(-10)};
        });
        assert.equal(second.count('acquisition_started'), 1, name);
      } else {
        await waitFor(async () =>
          (await owner2.lookupRequest(`unicode-${name}`)).state === 'ended');
        assert.equal(second.count('dispatch_reserved'), 0, name);
        assert.equal(second.count('acquisition_started'), 0, name);
      }
      await second.close();
    }
  });

// The read decision after Run acceptance outlives the resume lease: its
// Checkpoint is not persisted by the lapsed claim, and the next claim
// decides and holds the read, which then resumes to the Results.
test('A3: a read decided past its resume lease is held by the next claim',
  async t => {
    const leaseMs = 5_000;
    let slowReads = 1;
    const host = await historicalAcquiringHost(t, {runOutcome: 'delegate', extra: {
      leaseMs,
      decide: async view => {
        if (view.boundary === 'acquisition' && slowReads-- > 0) {
          await new Promise(resolve => setTimeout(resolve, leaseMs + 1_500));
        }
        return {decision: 'defer', subject: view.subject,
          authority: 'host-policy'};
      },
      answeringAuthorities: ['host-policy', 'reviewer']}});
    const client = await host.as('owner-token');
    const reviewer = await host.as('reviewer-token');
    await held(client, 'lapsed-a');
    const approve = async kind => {
      const checkpoint = await waitFor(async () => {
        const {items} = await reviewer.checkpoints();
        return items.find(item => item.kind === kind);
      }, host.diagnose);
      await reviewer.resolveCheckpoints([{checkpoint,
        decision: 'approved'}], {signer});
    };
    await approve('run_scope');
    await approve('read_access');
    await assertResults(client, 'lapsed-a', host.diagnose);
    assert.equal(host.count('acquisition_started'), 1);
    assert.equal(slowReads, -1);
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
