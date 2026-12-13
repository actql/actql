// Source-execution acceptance. Fresh-packed identity is established separately
// by the existing packed consumer; these tests do not claim package evidence.
import assert from 'node:assert/strict';
import test from 'node:test';
import {generateKeyPairSync} from 'node:crypto';
import {access, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {realpathSync} from 'node:fs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {connect as connectRemote, getSubmissionInput, getSubmissionOutcome,
  getSubmissionAttempt, explainSubmission, formatSubmission} from '../../packages/sdk/index.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {observeCombinedSubmissionMaintenance} from './fixtures/combined-submission-retirement.fixture.mjs';
import {configuration as modelConfiguration} from '../../scripts/fixtures/installed-infer-fixture.mjs';
import {providerBindingOriginals} from '../../scripts/fixtures/model-provider-binding-fixture.mjs';

const maintenance = observeCombinedSubmissionMaintenance();
test.after(() => maintenance.close());
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');

// Keep the signed Account configuration on the installed combined-model route.
async function retirementModelInstallation() {
  const environment = JSON.parse(await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const unexpectedModelWork = () => assert.fail('Submission retirement must not run a Model');
  return {
    modelInstallation: modelConfiguration(environment).installation,
    hostCapacityPolicy: environment.host_policy_profile.capacity,
    llm: {transport: () => [{providerId: 'models/packed', validatePrompt: () => false,
      bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
      physicalPreflight: unexpectedModelWork, observeEgress: unexpectedModelWork, invoke: unexpectedModelWork,
      quantityCapacity: {limits: {tokens: 1n, costUnits: 0n, durationMs: 1n},
        perAttempt: {tokens: 1n, costUnits: 0n, durationMs: 1n}},
    }]},
  };
}

// These public SQL inputs omit RESULT. The ordinary Source frontend selects
// its public_primary Result `main` (source_frontend/lower.mbt), while the
// internal stage keeps `rows`; no structured `answer` export is authored here.
function retainedIntentUsage(directory) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const originals = database.prepare(`SELECT CAST(body AS TEXT) AS body
      FROM actql_records WHERE namespace = 'client_submitted_intents'`).all();
    const usage = database.prepare(`SELECT revision, CAST(body AS TEXT) AS body
      FROM actql_records WHERE namespace = 'client_submitted_intent_usage' AND record_key = 'retained'`).get();
    const intents = originals.map(row => JSON.parse(row.body).intent);
    return {usage, intents};
  } finally {database.close();}
}

const invocationHint = 'Keep the original submission reference and use a currently authorized lookup. This invocation outcome does not establish another invocation\'s acceptance, grant permission to resubmit, or authorize changed input or a new restart decision.';
function observeAdmissionCounts(t, directory, combinedRetirement = false) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const combined = join(directory, stateDirectory, journalDatabaseFile);
  const read = observeHostSqlite(t, path => path === combined);
  return () => read(prepare => {
    assert.equal(prepare('PRAGMA application_id').get().application_id, localSqliteCombinedFormat.applicationId);
    const {intents, issued, requests} = prepare(`SELECT
      (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_submitted_intents') AS intents,
      (SELECT CAST(body AS TEXT) FROM actql_records
        WHERE namespace = 'client_submitted_intent_custody' AND record_key = 'issued') AS issued,
      (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_runs') AS requests`).get();
    assert.match(issued, /^(0|[1-9][0-9]*)$/u);
    assert(Number.isSafeInteger(Number(issued)));
    const counts = {intents, issued: Number(issued), requests};
    if (!combinedRetirement) return counts;
    const mark = prepare(`SELECT CAST(body AS TEXT) AS count FROM actql_records
      WHERE namespace = 'client_submitted_intent_retirement' AND record_key = 'retired'`).get();
    const count = mark?.count ?? '0';
    assert.match(count, /^(0|[1-9][0-9]*)$/u);
    assert(Number.isSafeInteger(Number(count)));
    return {...counts, retired: Number(count)};
  });
}

async function installedFixture(t, entrance, {loseSubmissionReply = false, outcome = 'allow', epochClock,
  observeAdmission = false, combinedRetirement = false, decide} = {}) {
  const root = await mkdtemp(join(tmpdir(), 'actql-d-submission-public-'));
  const directory = join(root, 'host');
  const storedAdmissionCounts = observeAdmission || combinedRetirement
    ? observeAdmissionCounts(t, join(realpathSync(root), 'host'), combinedRetirement) : undefined;
  const principalId = userInfo().username;
  const keys = generateKeyPairSync('ed25519');
  let computes = 0, client, host, server, port = 0, loseReply = loseSubmissionReply;
  const authorization = {
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'submission-public', entries: [{entry_id: 'acceptance', outcome,
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []},
      {entry_id: 'owner-read', outcome: 'allow', principal: {any_of: [principalId]},
        connection: {any_of: ['actql-remote-host']}, resource: {any_of: ['result/main', 'run']},
        operation: {any_of: ['read']}, exclusions: []}]}),
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    reviewReaders: [principalId], hostKey: {keyId: 'host',
      privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
    observe(name) {if (name === 'computed') computes++;},
    ...(decide === undefined ? {} : {decide}),
    ...(epochClock === undefined ? {} : {faultInjection: Object.assign(async () => {}, {
      submissionEpochTtlMs: 1000, submissionEpochNow: epochClock,
    })}),
  };
  const certificates = entrance === 'https' ? await fixtureCertificates(root) : undefined;
  const originalTrust = getCACertificates('default');
  if (certificates) setDefaultCACertificates([...originalTrust, certificates.ca.toString('utf8')]);
  const close = async () => {
    await client?.close(); client = undefined;
    if (server) {server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); server = undefined;}
    await host?.close(); host = undefined;
  };
  t.after(async () => {
    await close();
    if (certificates) setDefaultCACertificates(originalTrust);
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      console.error(`Submission acceptance fixture retained: ${root}`);
    } else {
      await rm(root, {recursive: true, force: true});
    }
  });
  const installation = {directory, authorization,
    ...(combinedRetirement ? await retirementModelInstallation() : {})};
  const open = async () => {
    if (entrance === 'local') client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      durability: 'durable', installation});
    else {
      host = await openInstalledRemoteHttpHost({...installation, authenticate: () => principalId});
      server = createServer({key: certificates.key, cert: certificates.cert}, (request, response) => {
        if (loseReply && ['/submit-intent', '/restart-intent'].some(route => request.url.endsWith(route))) {
          loseReply = false;
          // The installed handler commits its answer before calling end.
          // Drop only that response, without retrying the submission.
          response.end = () => {response.destroy(); return response;};
        }
        return host.handler(request, response);
      });
      await new Promise(resolve => server.listen(port, '127.0.0.1', resolve));
      port = server.address().port;
      client = await connectRemote({mode: 'remote', token: 'fixture-principal', durability: 'durable',
        endpoint: `https://127.0.0.1:${server.address().port}/`});
    }
  };
  await open();
  const retire = (reference, now) => {
    assert.deepEqual(storedAdmissionCounts(), {intents: 1, issued: 1, retired: 0, requests: 0});
    assert.equal(maintenance.retire(directory, reference, now, 0n), true);
    assert.deepEqual(storedAdmissionCounts(), {intents: 0, issued: 1, retired: 1, requests: 0});
  };
  return {get client() {return client;}, get computes() {return computes;},
    get root() {return root;}, get certificates() {return certificates;},
    get endpoint() {return server && `https://127.0.0.1:${server.address().port}/`;},
    loseNextReply() {loseReply = true;}, close, open, storedAdmissionCounts, retire};
}

test('selected submission quota does not aggregate history during admission or reopen', async t => {
  const statements = new WeakMap(), aggregate = [];
  const prepare = DatabaseSync.prototype.prepare;
  let selected, checked = 0, auditing = false;
  const census = f => {
    auditing = true;
    try {return f.storedAdmissionCounts();}
    finally {auditing = false;}
  };
  t.mock.method(DatabaseSync.prototype, 'prepare', function(sql, ...args) {
    const statement = Reflect.apply(prepare, this, [sql, ...args]);
    if (this.location() === selected) statements.set(statement, sql);
    return statement;
  });
  for (const method of ['get', 'iterate', 'all']) {
    const read = StatementSync.prototype[method];
    t.mock.method(StatementSync.prototype, method, function(...args) {
      const sql = statements.get(this);
      if (sql !== undefined && !auditing) {
        checked++;
        const namespaces = args.flatMap(arg => arg !== null && typeof arg === 'object' ? Object.values(arg) : [arg]);
        if (/\b(?:count|sum)\s*\(/iu.test(sql) &&
            (/client_submitted_intents|client_submission_restarts/u.test(sql) ||
             namespaces.some(value => value === 'client_submitted_intents' || value === 'client_submission_restarts'))) {
          aggregate.push(sql);
        }
      }
      return Reflect.apply(read, this, args);
    });
  }
  const text = "SELECT missing AS n, '猫' AS label";
  for (const history of [0, 5, 25]) {
    const f = await installedFixture(t, 'local', {observeAdmission: true});
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    selected = join(realpathSync(f.root), 'host', stateDirectory, journalDatabaseFile);
    // Reopen after selecting the exact fixture path so cached statements
    // carry their original SQL in the independent observation.
    await f.close();
    await f.open();
    for (let index = 0; index < history; index++) {
      const submissionRef = f.client.newSubmission({nonce: `history-${index}`});
      await assert.rejects(f.client.startSource(text, {format: 'sql', submissionRef}), {code: 'SubmissionNotAccepted'});
    }
    const observedBefore = checked;
    const refsBefore = census(f);
    assert.deepEqual(refsBefore, {intents: history, issued: history, requests: 0});
    const submissionRef = f.client.newSubmission({nonce: 'fresh-original'});
    await assert.rejects(f.client.startSource(text, {format: 'sql', submissionRef}), {code: 'SubmissionNotAccepted'});
    const original = await f.client.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'not_accepted');
    await f.close();
    await f.open();
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), original);
    assert.deepEqual(census(f), {intents: history + 1, issued: history + 1, requests: 0});
    assert.equal(f.computes, 0);
    assert(checked > observedBefore);
    assert.deepEqual(aggregate, []);
    await f.close();
  }
});

test('a combined Journal missing submission usage refuses before rebuilding it', async t => {
  const f = await installedFixture(t, 'local');
  const original = f.client.newSubmission({nonce: 'missing-submission-usage'});
  await assert.rejects(f.client.startSource('SELECT missing AS n', {format: 'sql', submissionRef: original}),
    {code: 'SubmissionNotAccepted'});
  await f.close();
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(f.root, 'host', stateDirectory, journalDatabaseFile);
  const database = new DatabaseSync(path);
  try {
    const deleted = database.prepare(`DELETE FROM actql_records
      WHERE namespace = 'client_submitted_intent_usage' AND record_key = 'retained'`).run();
    assert.equal(deleted.changes, 1);
  } finally {database.close();}
  const before = await readFile(path);
  let originalFailure;
  await assert.rejects(f.open(), error => {
    assert.equal(error.code, 'InstalledHostInitializationFailed');
    assert.equal(error.primaryFailure?.code, 'ClientSubmittedIntentCustodyLost');
    originalFailure = error;
    return true;
  });
  if (originalFailure.cleanupHandle !== undefined) {
    assert.equal((await originalFailure.cleanupHandle.retry()).pending, false);
  }
  assert.deepEqual(await readFile(path), before);
  assert.equal(f.computes, 0);
});

for (const phase of ['clock', 'intent']) for (const cut of ['before', 'after']) {
  test(`combined Submission ${phase} COMMIT reply lost ${cut} commit cannot certify refusal`, async t => {
    let now = 1_800_000_000_000;
    let path;
    const exec = DatabaseSync.prototype.exec;
    const prepare = DatabaseSync.prototype.prepare;
    let lost = 0;
    const failure = Object.assign(new Error('FixtureSubmissionCommitReplyLost'), {code: 'ClientSubmittedIntentCapacity'});
    t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
      if (sql === 'COMMIT' && path !== undefined && lost === 0 && this.location('main') === path) {
        const epoch = prepare.call(this, `SELECT CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'client_submission_epoch' AND record_key = 'authority'`).get();
        const intents = prepare.call(this, `SELECT 1 AS present FROM actql_records
          WHERE namespace = 'client_submitted_intents' LIMIT 1`).get();
        const selected = phase === 'clock'
          ? JSON.parse(epoch.body).observed_at === now && intents === undefined : intents !== undefined;
        if (selected) {
          lost++;
          if (cut === 'after') exec.call(this, sql);
          throw failure;
        }
      }
      return exec.call(this, sql);
    });
    const f = await installedFixture(t, 'local', {epochClock: () => now, observeAdmission: true});
    const reference = f.client.newSubmission({nonce: 'unknown-combined-submission'});
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    path = join(realpathSync(f.root), 'host', stateDirectory, journalDatabaseFile);
    now += 100;
    let returned, issue;
    try {returned = await f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: reference});}
    catch (cause) {issue = cause;}
    assert.equal(lost, 1);
    const admitted = phase === 'intent' && cut === 'after';
    if (admitted) {
      assert.equal(issue, undefined);
      assert(returned);
      assert.equal((await returned.wait()).status, 'succeeded');
    } else {
      assert.equal(returned, undefined);
      assert.equal(issue?.code, 'SubmissionUnknown');
    }
    await f.close();
    await f.open();
    const original = await f.client.lookupSubmission(reference);
    assert.equal(original.kind, admitted ? 'ready' : 'unresolvable');
    if (admitted) {
      assert.deepEqual(original.admission.ref, returned.ref);
      assert.deepEqual(await (await f.client.attach(returned.ref)).result('main').all(), [{n: 1}]);
    } else {
      assert.equal(original.problem.code, 'submission_history_unresolvable');
    }
    assert.deepEqual(await f.client.lookupSubmission(reference), original);
    assert.deepEqual(f.storedAdmissionCounts(), {
      intents: admitted ? 1 : 0, issued: admitted ? 1 : 0, requests: admitted ? 1 : 0,
    });
    assert.equal(f.computes, admitted ? 1 : 0);
  });
}

test('combined submission conflicts keep normalization and line endings distinct', async t => {
  const f = await installedFixture(t, 'local', {observeAdmission: true});
  const reference = f.client.newSubmission({nonce: 'original-exact-parameter'});
  const sql = 'SELECT @value AS value';
  const originalValue = 'e\u0301\r\n';
  const start = (value, attemptId) => f.client.startSource(sql, {format: 'sql',
    parameterDeclarations: {value: {type: 'string'}}, parameters: {value}, submissionRef: reference, attemptId});
  const original = await start(originalValue, 'first');
  assert.equal((await original.wait()).status, 'succeeded');
  for (const [index, value] of ['é\r\n', 'e\u0301\n', 'e\u0301\r'].entries()) {
    const attemptId = `changed-${index}`;
    await assert.rejects(start(value, attemptId), error => {
      assert.equal(error.code, 'SubmissionConflict');
      assert.deepEqual(getSubmissionAttempt(error).attemptRef, {operation: 'submit', attemptId});
      assert.equal(getSubmissionAttempt(error).reason, 'intent');
      assert.deepEqual(getSubmissionInput(error).parameters, {value});
      return true;
    });
  }
  const expected = {intents: 1, issued: 1, requests: 1};
  assert.deepEqual(f.storedAdmissionCounts(), expected);
  await f.close();
  await f.open();
  const submission = await f.client.lookupSubmission(reference);
  assert.equal(submission.kind, 'ready');
  assert.deepEqual(submission.admission.ref, original.ref);
  const restored = await f.client.attach(original.ref);
  assert.deepEqual(await restored.result('main').all(), [{value: originalValue}]);
  assert.deepEqual(f.storedAdmissionCounts(), expected);
  assert.equal(f.computes, 1);
});

test('a conflicting submission cannot certify Conflict after losing its rollback reply', async t => {
  let path, armed = false, losses = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
    if (armed && losses === 0 && sql === 'ROLLBACK' && this.location('main') === path) {
      losses++;
      exec.call(this, sql);
      throw new Error('FixtureConflictRollbackReplyLost');
    }
    return exec.call(this, sql);
  });
  const f = await installedFixture(t, 'local', {observeAdmission: true});
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  path = join(realpathSync(f.root), 'host', stateDirectory, journalDatabaseFile);
  const submissionRef = f.client.newSubmission({nonce: 'conflict-rollback'});
  const winner = await f.client.startSource('SELECT 2 AS n', {format: 'sql', submissionRef});
  assert.equal((await winner.wait()).status, 'succeeded');
  armed = true;
  await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef}), error => {
    assert.equal(error.code, 'SubmissionUnknown');
    assert.equal(getSubmissionAttempt(error), undefined);
    return true;
  });
  assert.equal(losses, 1);
  await f.close();
  await f.open();
  const original = await f.client.lookupSubmission(submissionRef);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.admission.ref, winner.ref);
  assert.deepEqual(await (await f.client.attach(winner.ref)).result('main').all(), [{n: 2}]);
  assert.deepEqual(f.storedAdmissionCounts(), {intents: 1, issued: 1, requests: 1});
  assert.equal(f.computes, 1);
});

test('missing combined Submission custody cannot certify an invocation refusal', async t => {
  const f = await installedFixture(t, 'local', {observeAdmission: true});
  const original = f.client.newSubmission({nonce: 'retained-submission-original'});
  const submit = (text, attemptId) => f.client.startSource(text, {format: 'sql', submissionRef: original, attemptId});
  await assert.rejects(submit('SELECT missing AS n', 'first-submission'), {code: 'SubmissionNotAccepted'});
  assert.deepEqual(f.storedAdmissionCounts(), {intents: 1, issued: 1, requests: 0});
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const directory = join(f.root, 'host');
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile));
  try {
    assert.equal(database.prepare("DELETE FROM actql_records WHERE namespace = 'client_submitted_intents'").run().changes, 1);
    const before = retainedIntentUsage(directory);
    assert.deepEqual(f.storedAdmissionCounts(), {intents: 0, issued: 1, requests: 0});
    for (const [text, attemptId] of [['SELECT missing AS n', 'same-unavailable'], ['SELECT 2 AS n', 'changed-unavailable']]) {
      await assert.rejects(submit(text, attemptId), error => {
        assert.equal(error.code, 'SubmissionUnknown');
        assert.equal(getSubmissionAttempt(error), undefined);
        assert.equal(getSubmissionOutcome(error), undefined);
        return true;
      });
    }
    assert.deepEqual(retainedIntentUsage(directory), before);
    assert.deepEqual(f.storedAdmissionCounts(), {intents: 0, issued: 1, requests: 0});
    assert.equal(f.computes, 0);
  } finally {database.close();}
});

test('Local and HTTPS admit a timed SQL Run while the wall clock advances', async t => {
  const WallDate = globalThis.Date;
  // Start below real wall time so a sampler captured during module loading
  // also disagrees with the advancing clock used by the public Host.
  let time = WallDate.now() - 60_000;
  const readClock = () => ++time;
  globalThis.Date = new Proxy(WallDate, {
    construct(target, args, newTarget) {
      return Reflect.construct(target, args.length === 0 ? [readClock()] : args, newTarget);
    },
    get(target, key, receiver) {
      return key === 'now' ? readClock : Reflect.get(target, key, receiver);
    },
  });
  try {
    for (const entrance of ['local', 'https']) {
      await t.test(entrance, async t => {
        const f = await installedFixture(t, entrance, {combinedRetirement: true});
        const run = await f.client.startSource('SELECT CURRENT_DATE = CURRENT_DATE() AS same_day', {format: 'sql'});
        assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
        assert.deepEqual(await run.result('main').all(), [{same_day: true}]);
        assert.equal(f.storedAdmissionCounts().requests, 1);
      });
    }
  } finally {
    globalThis.Date = WallDate;
  }
});

for (const entrance of ['local', 'https']) {
  test(`${entrance}: combined control history reads the selected Run after reconnect`, async t => {
    const f = await installedFixture(t, entrance, {observeAdmission: true});
    const run = await f.client.startSource('SELECT 1 AS n', {format: 'sql'});
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    await f.close();
    await f.open();
    const restored = await f.client.attach(run.ref);
    const operationRef = {run_ref: run.ref, operation_id: 'unissued-resume',
      command_cid: 'sha256:' + 'a'.repeat(64), accepted_from_revision: 0};
    const before = f.storedAdmissionCounts();
    assert.deepEqual(before, {intents: 1, issued: 1, requests: 1});
    assert.deepEqual(await restored.lookupControlOperation(operationRef),
      {state: 'unknown', reason: 'control_operation_unobserved'});
    await assert.rejects(restored.lookupControlOperation({...operationRef,
      run_ref: {...run.ref, runDefinitionCid: 'sha256:' + 'b'.repeat(64)}}),
      {code: 'InvalidRunControlOperationRef'});
    const stopped = AbortSignal.abort(new Error('stop control history'));
    await assert.rejects(restored.lookupControlOperation(operationRef, {signal: stopped}));
    const reconciled = await restored.reconcile();
    assert.equal(reconciled.status, 'succeeded');
    assert.deepEqual(await restored.result('main').all(), [{n: 1}]);
    assert.deepEqual(f.storedAdmissionCounts(), before);
    assert.equal(f.computes, 1);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    await access(join(f.root, 'host', stateDirectory, journalDatabaseFile));
    await assert.rejects(access(join(f.root, 'host/requests/client-requests.sqlite3')), {code: 'ENOENT'});
  });

  test(`${entrance}: preparation authorization denial retains the accepted original submission`, async t => {
    const f = await installedFixture(t, entrance, {outcome: 'deny', observeAdmission: true});
    const submissionRef = f.client.newSubmission({nonce: 'denied-invocation'});
    const before = f.storedAdmissionCounts();
    assert.deepEqual(before, {intents: 0, issued: 0, requests: 0});
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef,
      attemptId: 'authorization-invocation'}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      assert.equal(getSubmissionAttempt(error).kind, 'recorded');
      assert.equal(getSubmissionOutcome(error).kind, 'preparation_failed');
      assert.equal(explainSubmission(error).observation, 'preparation_failed');
      assert.deepEqual(explainSubmission(error).next.submissionRef, submissionRef);
      assert.equal(Object.hasOwn(explainSubmission(error), 'guarantee'), false);
      assert.equal(explainSubmission({...error}), undefined);
      assert.deepEqual(JSON.parse(formatSubmission(error, {format: 'json'})).explanation, explainSubmission(error));
      return true;
    });
    assert.deepEqual(f.storedAdmissionCounts(), {intents: 1, issued: 1, requests: 0});
    assert.equal(f.computes, 0);
  });

  test(`${entrance}: typed Submission Conflict and AlreadySatisfied preserve the installed original Run`, async t => {
    const f = await installedFixture(t, entrance, {observeAdmission: true});
    const submissionRef = f.client.newSubmission({nonce: 'typed-original'});
    const original = await f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef,
      attemptId: 'typed-first-invocation'});
    assert.equal(getSubmissionAttempt(original).kind, 'recorded');
    assert.equal((await original.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.deepEqual(await original.result('main').all(), [{n: 1}]);
    const before = f.storedAdmissionCounts();
    await assert.rejects(f.client.startSource('SELECT 2 AS n', {format: 'sql', submissionRef,
      attemptId: 'typed-changed-invocation'}), error => {
      assert.equal(error.code, 'SubmissionConflict');
      assert.equal(getSubmissionAttempt(error).reason, 'intent');
      assert.deepEqual(getSubmissionAttempt(error).attemptRef,
        {operation: 'submit', attemptId: 'typed-changed-invocation'});
      assert.deepEqual(getSubmissionAttempt(error).submissionRef, submissionRef);
      assert.equal(getSubmissionOutcome(error), undefined);
      const expected = {observation: 'conflict', reason: 'intent',
        attemptRef: {operation: 'submit', attemptId: 'typed-changed-invocation'}, submissionRef,
        summary: 'The Host reports a conflicting intent for this original submission identity.',
        hint: invocationHint, next: {operation: 'lookupSubmission', submissionRef,
          lookupContext: getSubmissionInput(error).lookupContext}};
      assert.deepEqual(explainSubmission(error), expected, '[check-mutation:submit-attempt-conflict]');
      assert.equal(Object.hasOwn(explainSubmission(error), 'guarantee'), false);
      assert.equal(explainSubmission({...error}), undefined);
      assert.deepEqual(JSON.parse(formatSubmission(error, {format: 'json'})).explanation, expected);
      assert.deepEqual(f.storedAdmissionCounts(), before);
      return true;
    });
    assert.equal(f.computes, 1);
    const replay = await f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef,
      attemptId: 'typed-original-replay'});
    assert.equal(getSubmissionAttempt(replay).kind, 'already_satisfied');
    assert.deepEqual(replay.ref, original.ref);
    assert.deepEqual(await replay.result('main').all(), [{n: 1}]);
    assert.equal(f.computes, 1);
    await f.close(); await f.open();
    const restored = await f.client.lookupSubmission(submissionRef);
    assert.equal(restored.kind, 'ready');
    assert.deepEqual(restored.admission.ref, original.ref);
    assert.equal(f.computes, 1, 'lookup never dispatches a new Compute');
  });

  test(`${entrance}: typed fresh-epoch refusal is distinct from the durable original acceptance`, async t => {
    let now = 1_800_000_000_000;
    const f = await installedFixture(t, entrance, {epochClock: () => now, observeAdmission: true});
    const submissionRef = f.client.newSubmission({nonce: 'accepted-before-expiry'});
    const original = await f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef,
      attemptId: 'accepted-invocation'});
    assert.equal((await original.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    now += 1000;
    const fresh = f.client.newSubmission({nonce: 'fresh-after-expiry'});
    const before = f.storedAdmissionCounts();
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: fresh,
      attemptId: 'expired-invocation'}), error => {
      assert.equal(error.code, 'SubmissionRefused');
      assert.equal(getSubmissionAttempt(error).reason, 'epoch_expired');
      assert.equal(getSubmissionAttempt(error).guarantee, 'attempt_uncommitted_unconsumed');
      assert.deepEqual(getSubmissionAttempt(error).submissionRef, fresh);
      assert.deepEqual(getSubmissionAttempt(error).attemptRef,
        {operation: 'submit', attemptId: 'expired-invocation'});
      assert.equal(getSubmissionOutcome(error), undefined);
      const expected = {observation: 'refused', reason: 'epoch_expired',
        guarantee: 'attempt_uncommitted_unconsumed',
        attemptRef: {operation: 'submit', attemptId: 'expired-invocation'}, submissionRef: fresh,
        summary: 'The Host refused this submission invocation because its submitted epoch has expired. This does not establish the original submission outcome.',
        hint: invocationHint, next: {operation: 'lookupSubmission', submissionRef: fresh,
          lookupContext: getSubmissionInput(error).lookupContext}};
      assert.deepEqual(explainSubmission(error), expected, '[check-mutation:submit-attempt-refused]');
      assert.equal(explainSubmission({...error}), undefined);
      assert.deepEqual(JSON.parse(formatSubmission(error, {format: 'json'})).explanation, expected);
      assert.deepEqual(f.storedAdmissionCounts(), before);
      return true;
    });
    assert.equal(f.computes, 1);
    const retained = await f.client.lookupSubmission(submissionRef);
    assert.equal(retained.kind, 'ready');
    assert.deepEqual(retained.admission.ref, original.ref);
    assert.deepEqual(await original.result('main').all(), [{n: 1}]);
    assert.equal(f.computes, 1);
  });
}

for (const [entrance, loseSubmissionReply, defaultSubmission] of [
  ['local', false, false], ['https', false, false], ['https', true, false],
  ['local', false, true], ['https', false, true],
]) {
  test(`${entrance}${loseSubmissionReply ? ' lost reply' : ''}${defaultSubmission ? ' default submission' : ''}: ordinary installed Program retains its submission identity and Run after Host restart`, async t => {
    const f = await installedFixture(t, entrance, {loseSubmissionReply});
    let client = f.client;
    let submissionRef = defaultSubmission ? undefined : client.newSubmission({nonce: 'ordinary-original'});
    let run, recovery;
    if (loseSubmissionReply) {
      await assert.rejects(client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef}), error => {
        assert.deepEqual(getSubmissionInput(error).submissionRef, submissionRef);
        assert.equal(explainSubmission(error).observation, 'acceptance_unknown');
        assert.deepEqual(explainSubmission(error).next.submissionRef, submissionRef);
        recovery = client.recoverRequest(error);
        return error.code === 'SubmissionUnknown';
      });
      const original = await recovery.lookup();
      assert.equal(original.kind, 'ready');
      run = await recovery.attach(original);
    } else {
      const pending = client.startSource('SELECT 1 AS n', {format: 'sql',
        ...(submissionRef === undefined ? {} : {submissionRef})});
      if (defaultSubmission) {
        submissionRef = getSubmissionInput(pending).submissionRef;
        assert.deepEqual(submissionRef.epoch, client.profile.submissionEpoch);
      }
      run = await pending;
      recovery = client.recoverRequest(run);
    }
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.deepEqual(await run.result('main').all(), [{n: 1}]);
    assert.deepEqual(recovery.target.submissionRef, submissionRef);
    const savedTarget = JSON.parse(JSON.stringify(recovery.target));
    const first = await recovery.lookup();
    assert.equal(first.kind, 'ready');
    assert.deepEqual(first.admission.ref, run.ref);
    assert.deepEqual(explainSubmission(first), {observation: 'run_reference_received',
      summary: 'The Host returned a validated Run reference. Check the current Run state for execution progress.',
      next: {operation: 'status', ref: run.ref}});
    assert.equal(f.computes, 1);
    await f.close(); await f.open(); client = f.client;
    assert.notDeepEqual(client.newSubmission({nonce: submissionRef.nonce}), submissionRef);
    const restored = client.recoverRequest(savedTarget);
    const found = await restored.lookup();
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.submissionRef, submissionRef);
    assert.deepEqual(found.admission.ref, run.ref);
    assert.deepEqual((await restored.attach(found)).ref, run.ref);
    await assert.rejects(restored.attach({...found}), {code: 'InvalidRequestRecoveryObservation'});
    const repeated = await client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef});
    assert.deepEqual(repeated.ref, run.ref);
    assert.deepEqual(await repeated.result('main').all(), [{n: 1}]);
    assert.equal(f.computes, 1);
  });
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: an accepted unsupported pre-Run wait remains a preparation failure after reconnect`, async t => {
    const f = await installedFixture(t, entrance, {outcome: 'delegate'});
    const pending = f.client.startSource('SELECT 1 AS n', {format: 'sql'});
    const original = getSubmissionInput(pending);
    let outcome, recovery;
    let returnedRun, failure;
    try {returnedRun = await pending;} catch (error) {failure = error;}
    const root = join(f.root, 'host');
    for (const name of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3']) {
      await assert.rejects(access(join(root, name)), {code: 'ENOENT'});
    }
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    let records;
    try {
      const select = database.prepare('SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = ? ORDER BY record_key');
      records = {
        checkpoints: select.all('client_checkpoint_id_index'),
        runs: select.all('client_runs'),
        intents: select.all('client_submitted_intents').map(row => JSON.parse(row.body)),
      };
    } finally {database.close();}
    const listed = await f.client.checkpoints();
    await writeFile(join(f.root, 'unsupported-wait-observation.json'), JSON.stringify({
      entrance, original, outcome: getSubmissionOutcome(failure ?? returnedRun),
      failureCode: failure?.code, returnedRef: returnedRun?.ref,
      records, listed, computes: f.computes,
    }), {mode: 0o600});
    // Durable Checkpoint and Run records must be absent even when no Compute ran.
    assert.deepEqual({outcome: getSubmissionOutcome(failure ?? returnedRun)?.kind,
      checkpoints: records.checkpoints.length, runs: records.runs.length,
      intents: records.intents.map(row => row.phase), listed: listed.items.length, computes: f.computes},
    {outcome: 'preparation_failed', checkpoints: 0, runs: 0,
      intents: ['preparation_failed'], listed: 0, computes: 0},
    '[check-mutation:unsupported-preparation-wait]');
    await assert.rejects(async () => {throw failure;}, error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      assert.deepEqual(getSubmissionInput(error), original);
      recovery = f.client.recoverRequest(error);
      outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'preparation_failed');
      assert.deepEqual(outcome.submissionRef, original.submissionRef);
      assert.equal(outcome.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
      assert.equal(Object.hasOwn(outcome, 'admission'), false);
      const expected = {observation: 'preparation_failed',
        summary: 'The Host accepted this submission, then preparation failed. No Run reference was returned; this is not a rejection before acceptance.',
        hint: 'Keep the original submission reference and use an authorized lookup. This observation grants no permission to resubmit, execute or release resources.',
        problem: {code: 'ACTQL_E_DELEGATION_UNAVAILABLE', classification: 'operation_failed'},
        next: {operation: 'lookupSubmission', submissionRef: original.submissionRef,
          lookupContext: original.lookupContext}};
      assert.deepEqual(explainSubmission(error), expected, '[check-mutation:submission-public-phase]');
      assert.deepEqual(JSON.parse(formatSubmission(error, {format: 'json'})).explanation, expected);
      return true;
    });
    assert.equal(f.computes, 0);
    assert.deepEqual((await f.client.checkpoints()).items, []);
    const found = await recovery.lookup();
    assert.deepEqual(found, outcome);
    await assert.rejects(recovery.attach(found), {code: 'InvalidRequestRecoveryObservation'});
    assert.equal(explainSubmission(found).observation, 'preparation_failed');
    await f.close(); await f.open();
    const recovered = await f.client.lookupSubmission(original.submissionRef);
    assert.deepEqual(recovered, outcome);
    assert.equal(explainSubmission(recovered).observation, 'preparation_failed');
    assert.deepEqual(explainSubmission(recovered).next.submissionRef, original.submissionRef);
    assert.deepEqual((await f.client.checkpoints()).items, []);
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql',
      submissionRef: original.submissionRef}), error => {
      assert.deepEqual(getSubmissionOutcome(error), outcome);
      return error.code === 'SubmissionPreparationFailed';
    });
    assert.equal(f.computes, 0);
  });
}

for (const [entrance, lostReply] of [['local', false], ['https', false], ['https', true]]) {
  test(`${entrance}${lostReply ? ' lost reply' : ''}: explicit unresolved-history restart retains both identities at the public Host`, async t => {
    let now = 1_800_000_000_000;
    const f = await installedFixture(t, entrance, {epochClock: () => now, combinedRetirement: true});
    const originalRef = f.client.newSubmission({nonce: 'original-retired-refusal'});
    await assert.rejects(f.client.startSource('SELECT missing AS n', {format: 'sql', submissionRef: originalRef}),
      {code: 'SubmissionNotAccepted'});
    assert.equal(f.computes, 0);
    await f.close(); now += 1000;
    await f.open();
    f.retire(originalRef, now);
    await f.close();
    await f.open();
    assert.equal((await f.client.lookupSubmission(originalRef)).kind, 'unresolvable');
    const freshRef = f.client.newSubmission({nonce: 'deliberately-new-work'});
    const unresolvedHistory = {submissionRef: originalRef, acknowledgement: 'possible_prior_execution_and_effects'};
    // Persist the exact original, new identity and decision before first send.
    await writeFile(join(f.root, 'explicit-restart.json'), JSON.stringify({
      submissionRef: freshRef, unresolvedHistory, text: 'SELECT 1 AS n', format: 'sql',
    }), {flag: 'wx', mode: 0o600});
    if (lostReply) f.loseNextReply();
    const pending = f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: freshRef, unresolvedHistory});
    assert.deepEqual(getSubmissionInput(pending).unresolvedHistory, unresolvedHistory);
    let run;
    if (lostReply) {
      await assert.rejects(pending, error => {
        assert.deepEqual(getSubmissionInput(error).unresolvedHistory, unresolvedHistory);
        return error.code === 'SubmissionUnknown';
      });
      const found = await f.client.lookupSubmission(freshRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.unresolvedHistory, unresolvedHistory);
      run = await f.client.attach(found.admission.ref);
    } else run = await pending;
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.deepEqual(await run.result('main').all(), [{n: 1}]);
    const expected = await f.client.lookupSubmission(freshRef);
    assert.deepEqual(expected.unresolvedHistory, unresolvedHistory);
    assert.deepEqual(expected.admission.ref, run.ref);
    assert.equal(f.computes, 1);
    await f.close(); await f.open();
    assert.deepEqual(await f.client.lookupSubmission(freshRef), expected);
    assert.deepEqual(await f.client.lookupSubmission(freshRef), expected);
    assert.equal((await f.client.lookupSubmission(originalRef)).kind, 'unresolvable');
    assert.equal(f.computes, 1, 'read-only recovery neither submits nor recomputes');
    console.log('SUBMISSION_RESTART_PUBLIC_EVIDENCE', JSON.stringify({root: f.root, entrance,
      lostReply, originalRef, freshRef, restored: expected.kind, computes: 1}));
  });
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: durable input rejection explains nonacceptance and survives original lookup`, async t => {
    const f = await installedFixture(t, entrance);
    const pending = f.client.startSource('SELECT missing AS n', {format: 'sql'});
    const original = getSubmissionInput(pending);
    let outcome;
    await assert.rejects(pending, error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.problem, {code: 'ClientProgramInvalidInput', classification: 'invalid_input'});
      const expected = {observation: 'not_accepted',
        summary: 'The Host durably rejected this submission before acceptance. Its identity is consumed; no Run reference was returned.',
        hint: 'Keep the original submission reference and use an authorized lookup. This observation grants no permission to resubmit, execute or release resources.',
        problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'},
        next: {operation: 'lookupSubmission', submissionRef: original.submissionRef,
          lookupContext: original.lookupContext}};
      assert.deepEqual(explainSubmission(error), expected, '[check-mutation:submission-public-phase]');
      assert.deepEqual(JSON.parse(formatSubmission(error, {format: 'json'})).explanation, expected);
      assert.equal(explainSubmission({...error}), undefined);
      return true;
    });
    assert.equal(f.computes, 0);
    await f.close(); await f.open();
    const found = await f.client.lookupSubmission(original.submissionRef);
    assert.deepEqual(found, outcome);
    assert.equal(explainSubmission(found).observation, 'not_accepted');
    assert.deepEqual(explainSubmission(found).next.submissionRef, original.submissionRef);
    await assert.rejects(f.client.startSource('SELECT missing AS n', {format: 'sql',
      submissionRef: original.submissionRef}), error => {
      assert.deepEqual(getSubmissionOutcome(error), outcome);
      assert.equal(explainSubmission(error).observation, 'not_accepted');
      return error.code === 'SubmissionNotAccepted';
    });
    assert.equal(f.computes, 0);
  });
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: retired pre-Run history stays unresolvable at the public original lookup`, async t => {
    let now = 1_800_000_000_000;
    const f = await installedFixture(t, entrance, {epochClock: () => now, combinedRetirement: true});
    const submissionRef = f.client.newSubmission({nonce: 'retired-original-refusal'});
    await writeFile(join(f.root, 'retired-original-submission.json'),
      JSON.stringify({submissionRef, text: 'SELECT missing AS n', format: 'sql'}),
      {flag: 'wx', mode: 0o600});
    await assert.rejects(f.client.startSource('SELECT missing AS n', {format: 'sql', submissionRef}),
      error => error.code === 'SubmissionNotAccepted');
    const original = await f.client.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'not_accepted');
    assert.equal(f.computes, 0);
    await f.close();
    now += 1000;
    // Trusted Host retention maintenance uses the same existing request
    // journal. Client observation below never invokes this maintenance API.
    await f.open();
    f.retire(submissionRef, now);
    await f.close();
    await f.open();
    const expected = {kind: 'unresolvable', submissionRef,
      problem: {code: 'submission_history_unresolvable'}};
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), expected);
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), expected);
    assert.equal(f.computes, 0);
    console.log('RETIRED_SUBMISSION_PUBLIC_EVIDENCE', JSON.stringify({root: f.root,
      entrance, submissionRef, original: original.kind, restored: expected.kind, computes: 0}));
  });
}

test('a retired pre-Run submission cannot erase a different Run-connected ready receipt', async t => {
  let now = 1_800_000_000_000;
  const f = await installedFixture(t, 'local', {epochClock: () => now, combinedRetirement: true});
  const root = join(f.root, 'host');
  const linked = f.client.newSubmission({nonce: 'run-connected-original'});
  const rejected = f.client.newSubmission({nonce: 'terminal-pre-run-original'});
  const run = await f.client.startSource('SELECT 7 AS n', {format: 'sql', submissionRef: linked});
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  await assert.rejects(f.client.startSource('SELECT missing AS n',
    {format: 'sql', submissionRef: rejected}), {code: 'SubmissionNotAccepted'});
  const ready = await f.client.lookupSubmission(linked);
  assert.deepEqual(ready.admission.ref, run.ref);
  const counts = {intents: 2, issued: 2, retired: 0, requests: 1};
  assert.throws(() => maintenance.retire(root, rejected, now, 0n),
    {code: 'ClientSubmittedIntentRetirementConflict'});
  assert.deepEqual(f.storedAdmissionCounts(), counts);
  await f.close();
  now = Math.max(linked.epoch.expiresAt, rejected.epoch.expiresAt);
  await f.open();
  assert.deepEqual(f.storedAdmissionCounts(), counts);
  const journal = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
  let revision;
  try {
    const rows = journal.prepare(`SELECT revision FROM actql_records WHERE namespace = 'client_submitted_intents'
      AND json_extract(CAST(body AS TEXT), '$.phase') = 'ready'`).all();
    assert.equal(rows.length, 1);
    revision = BigInt(rows[0].revision);
  } finally {journal.close();}
  assert.throws(() => maintenance.retire(root, linked, now, revision),
    {code: 'ClientSubmittedIntentRetirementConflict'});
  assert.throws(() => maintenance.retire(root, rejected, now, 1n),
    {code: 'ClientSubmittedIntentRetirementConflict'});
  assert.deepEqual(f.storedAdmissionCounts(), counts);
  assert.equal(maintenance.retire(root, rejected, now, 0n), true);
  await f.close();
  await f.open();
  assert.deepEqual(f.storedAdmissionCounts(), {...counts, intents: 1, retired: 1});
  assert.deepEqual(await f.client.lookupSubmission(linked), ready);
  assert.equal((await f.client.lookupSubmission(rejected)).kind, 'unresolvable');
  assert.deepEqual(await (await f.client.attach(run.ref)).result('main').all(), [{n: 7}]);
  assert.equal(f.computes, 1);
});

test('public restart cannot replace a submission whose original Run remains available', async t => {
  let now = 1_800_000_000_000;
  const f = await installedFixture(t, 'local', {epochClock: () => now, combinedRetirement: true});
  const original = f.client.newSubmission({nonce: 'original-run-for-restart'});
  const run = await f.client.startSource('SELECT 7 AS n', {format: 'sql', submissionRef: original});
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const ready = await f.client.lookupSubmission(original);
  const counts = {intents: 1, issued: 1, retired: 0, requests: 1};
  const unresolvedHistory = {submissionRef: original, acknowledgement: 'possible_prior_execution_and_effects'};
  for (const expired of [false, true]) {
    await f.close();
    now = original.epoch.expiresAt - (expired ? 0 : 1);
    await f.open();
    const fresh = f.client.newSubmission({nonce: expired ? 'restart-expired-prior' : 'restart-live-prior'});
    assert(fresh.epoch.expiresAt > original.epoch.expiresAt);
    await assert.rejects(f.client.startSource('SELECT 8 AS n',
      {format: 'sql', submissionRef: fresh, unresolvedHistory}), error => {
      assert.equal(error.code, 'SubmissionUnknown');
      assert.equal(getSubmissionOutcome(error), undefined);
      return true;
    });
    assert.deepEqual(await f.client.lookupSubmission(original), ready);
    assert.equal((await f.client.lookupSubmission(fresh)).kind, 'unresolvable');
    assert.deepEqual(f.storedAdmissionCounts(), counts);
    assert.equal(f.computes, 1);
  }
});

test('installed HTTPS Host refuses epoch-less legacy execution without a Run', async t => {
  const f = await installedFixture(t, 'https');
  const response = await fetch(new URL('actql/client/0.1/submit', f.endpoint), {
    method: 'POST', headers: {'content-type': 'application/json',
      authorization: 'Bearer fixture-principal'},
    body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
      consentRefs: [], runners: [], durability: 'durable'},
    requestId: 'legacy-unbound', kind: 'aql', input: {text: 'SELECT 1 AS n', format: 'sql'},
    parameters: null}),
  });
  assert.equal(response.status, 400);
  assert.deepEqual(await response.json(), {code: 'ClientSubmissionReferenceRequired'});
  assert.deepEqual(await f.client.lookupRequest('legacy-unbound'), {kind: 'not_found'});
  assert.equal(f.computes, 0);
});

for (const entrance of ['local', 'https']) {
  test(`${entrance}: exact epoch expiry and restart fence new work while retaining original acceptance`, async t => {
    let clock = Date.now();
    const f = await installedFixture(t, entrance, {epochClock: () => clock, observeAdmission: true});
    const saved = f.client.newSubmission({nonce: 'accepted-before-expiry'});
    const unaccepted = f.client.newSubmission({nonce: 'never-accepted'});
    clock = saved.epoch.expiresAt - 1;
    const pending = f.client.sql('SELECT 1 AS n', undefined, {submissionRef: saved});
    assert.deepEqual(getSubmissionInput(pending).submissionRef, saved);
    const result = await pending;
    assert.deepEqual(await result.all(), [{n: 1}]);
    const original = await f.client.lookupSubmission(saved);
    assert.equal(original.kind, 'ready');
    assert.equal(f.computes, 1);
    const counts = {intents: 1, issued: 1, requests: 1};
    assert.deepEqual(f.storedAdmissionCounts(), counts);
    clock = saved.epoch.expiresAt;
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: unaccepted}));
    const unresolved = await f.client.lookupSubmission(unaccepted);
    assert.equal(unresolved.kind, 'unresolvable');
    assert.deepEqual(explainSubmission(unresolved), {observation: 'history_unresolvable',
      summary: 'The Host cannot establish the original submission outcome. Work may already have started.',
      hint: 'Keep the original submission reference and use an authorized lookup. This observation grants no permission to resubmit, execute or release resources.',
      next: {operation: 'lookupSubmission', submissionRef: unaccepted,
        lookupContext: {endpoint: f.endpoint ?? 'actql:embedded', scopeRef: f.client.profile.scopeRef}}},
    '[check-mutation:submission-public-history]');
    assert.deepEqual(await f.client.lookupSubmission(saved), original);
    assert.deepEqual(f.storedAdmissionCounts(), counts);
    assert.equal(f.computes, 1);
    await f.close();
    clock = saved.epoch.notBefore; // The persisted high-water clock cannot go backwards.
    await f.open();
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: unaccepted}));
    assert.equal((await f.client.lookupSubmission(unaccepted)).kind, 'unresolvable');
    assert.deepEqual(await f.client.lookupSubmission(saved), original);
    assert.deepEqual(f.storedAdmissionCounts(), counts);
    const replay = await f.client.sql('SELECT 1 AS n', undefined, {submissionRef: saved});
    assert.deepEqual(replay.execution.ref, original.admission.ref);
    assert.deepEqual(await replay.all(), [{n: 1}]);
    assert.equal(f.computes, 1, 'expiry/restart observation and replay never create a second Compute');
  });
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: submission expiry is rechecked atomically after awaited preparation approval`, async t => {
    let clock = 1_800_000_000_000;
    let decisionCalls = 0;
    const entered = Promise.withResolvers();
    const release = Promise.withResolvers();
    const f = await installedFixture(t, entrance, {outcome: 'delegate', epochClock: () => clock,
      observeAdmission: true, async decide(view) {
        assert.equal(view.boundary, 'preparation');
        decisionCalls++;
        if (decisionCalls === 1) {
          entered.resolve();
          await release.promise;
        }
        return {decision: 'permit', subject: view.subject, authority: 'reviewer', claims: []};
      }});
    const reference = f.client.newSubmission({nonce: 'expires-during-preparation'});
    const refused = cause => cause?.code === 'SubmissionRefused' &&
      getSubmissionAttempt(cause).reason === 'epoch_expired' &&
      getSubmissionAttempt(cause).guarantee === 'attempt_uncommitted_unconsumed';
    const submit = () => f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef: reference,
      signal: AbortSignal.timeout(15000)});
    const pending = assert.rejects(submit(), refused);
    const noAdmission = {intents: 0, issued: 0, requests: 0};
    try {
      await Promise.race([entered.promise, pending.then(() => assert.fail('Expired before the first decision'))]);
      assert.deepEqual(f.storedAdmissionCounts(), noAdmission);
      clock = reference.epoch.expiresAt;
    } finally {release.resolve();}
    await pending;
    assert.equal(decisionCalls, 1);
    assert.deepEqual(f.storedAdmissionCounts(), noAdmission);
    assert.equal(f.computes, 0);
    await f.close();
    clock = reference.epoch.notBefore;
    await f.open();
    await assert.rejects(submit(), refused);
    assert.equal(decisionCalls, 1);
    assert.deepEqual(f.storedAdmissionCounts(), noAdmission);
    assert.equal(f.computes, 0);
  });
}

for (const entrance of ['local', 'https']) {
  test(`${entrance}: expired retired submission cannot regain admission custody or create a Run`, async t => {
    let now = 1_800_000_000_000;
    const f = await installedFixture(t, entrance, {epochClock: () => now, combinedRetirement: true});
    const originalRef = f.client.newSubmission({nonce: 'expired-retired-admission'});
    const text = "SELECT missing AS n, '猫' AS label";
    const directory = join(f.root, 'host');
    await assert.rejects(f.client.startSource(text,
      {format: 'sql', submissionRef: originalRef}), {code: 'SubmissionNotAccepted'});
    const acceptedUsage = retainedIntentUsage(directory);
    assert.equal(acceptedUsage.intents.length, 1);
    const [originalIntent] = acceptedUsage.intents;
    assert.match(originalIntent, /猫/u);
    assert(Buffer.byteLength(originalIntent, 'utf8') > originalIntent.length);
    const bytes = Buffer.byteLength(originalIntent, 'utf8');
    assert.deepEqual({...acceptedUsage.usage}, {revision: 1, body: `1:${bytes}`});
    assert.equal(f.computes, 0);
    await f.close(); now = originalRef.epoch.expiresAt;
    await f.open();
    f.retire(originalRef, now);
    const retiredUsage = retainedIntentUsage(directory);
    assert.deepEqual(retiredUsage.intents, []);
    assert.deepEqual({...retiredUsage.usage}, {revision: 2, body: '0:0'});
    await f.close();
    await f.open();
    const counts = f.storedAdmissionCounts;
    const expectedCounts = {intents: 0, issued: 1, retired: 1, requests: 0};
    assert.deepEqual(counts(), expectedCounts);
    // Corrected text cannot reactivate an expired original identity, even
    // after its per-submission record has been retired by the same Owner.
    let returned, errorCode;
    try {
      returned = await f.client.startSource('SELECT 1 AS n',
        {format: 'sql', submissionRef: originalRef});
    } catch (cause) {
      if (cause?.code !== 'SubmissionRefused') throw cause;
      assert.equal(getSubmissionAttempt(cause).reason, 'epoch_expired');
      assert.equal(getSubmissionAttempt(cause).guarantee, 'attempt_uncommitted_unconsumed');
      assert.deepEqual(getSubmissionAttempt(cause).submissionRef, originalRef);
      errorCode = cause.code;
    }
    const observed = counts();
    await writeFile(join(f.root, 'expired-admission-observation.json'), JSON.stringify({
      originalRef, now, expectedCounts, observed, errorCode,
      returnedRef: returned?.ref, computes: f.computes,
    }), {mode: 0o600});
    assert.deepEqual(observed, expectedCounts, '[check-mutation:expired-admission-custody]');
    assert.equal(returned, undefined, '[check-mutation:expired-admission-run]');
    assert.equal(f.computes, 0, '[check-mutation:expired-admission-compute]');
    const expectedLookup = {kind: 'unresolvable', submissionRef: originalRef,
      problem: {code: 'submission_history_unresolvable'}};
    assert.deepEqual(await f.client.lookupSubmission(originalRef), expectedLookup);
    assert.deepEqual(await f.client.lookupSubmission(originalRef), expectedLookup);
    assert.deepEqual(counts(), expectedCounts);
    await f.close(); now = originalRef.epoch.notBefore;
    await f.open();
    await assert.rejects(f.client.startSource('SELECT 1 AS n',
      {format: 'sql', submissionRef: originalRef}), error => {
      assert.equal(error.code, 'SubmissionRefused');
      assert.equal(getSubmissionAttempt(error).reason, 'epoch_expired');
      assert.deepEqual(getSubmissionAttempt(error).submissionRef, originalRef);
      return true;
    });
    assert.deepEqual(await f.client.lookupSubmission(originalRef), expectedLookup);
    assert.deepEqual(counts(), expectedCounts);
    assert.equal(f.computes, 0);
  });
}

// Execute only when the matching-target native gate supplies its real binary.
// A refusal's phase and public input category survive the original lookup.
// This test uses the installed preparation/check/journal owners, with no Run.
for (const entrance of ['local', 'https']) {
  test(`${entrance}: durable known-input category survives original submission lookup after Host restart`, async t => {
    const f = await installedFixture(t, entrance);
    const submissionRef = f.client.newSubmission({nonce: 'known-input-original'});
    const pending = f.client.startSource('SELECT missing AS n', {format: 'sql', submissionRef});
    const original = getSubmissionInput(pending);
    let outcome;
    await assert.rejects(pending, error => {
      outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.deepEqual(outcome.problem, {code: 'ClientProgramInvalidInput', classification: 'invalid_input'});
      assert.equal('admission' in outcome, false);
      return true;
    });
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), outcome);
    assert.equal(f.computes, 0);
    await f.close(); await f.open();
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), outcome);
    await assert.rejects(f.client.startSource(original.input.text,
      {format: original.input.format, submissionRef}), error => {
      assert.deepEqual(getSubmissionOutcome(error), outcome);
      return true;
    });
    // This initial Owner decision certifies the changed invocation's conflict,
    // without replacing the original durable input rejection or its custody.
    await assert.rejects(f.client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef,
      attemptId: 'known-input-changed-invocation'}), error => {
      assert.equal(error.code, 'SubmissionConflict');
      assert.equal(getSubmissionAttempt(error).reason, 'intent');
      assert.deepEqual(getSubmissionAttempt(error).attemptRef,
        {operation: 'submit', attemptId: 'known-input-changed-invocation'});
      assert.equal(getSubmissionOutcome(error), undefined);
      assert.deepEqual(getSubmissionInput(error).submissionRef, submissionRef);
      return true;
    });
    assert.deepEqual(await f.client.lookupSubmission(submissionRef), outcome);
    assert.equal(f.computes, 0, 'lookup/replay never prepares a new Run or performs Model/Effect work');
  });
}

// Ordinary Node gates still exercise both public SDK entrances above.
if (process.env.ACTQL_NATIVE_SUBMISSION_CLIENT) {
  test('Native HTTPS: original submission survives a lost reply and Host restart', async t => {
    const f = await installedFixture(t, 'https', {loseSubmissionReply: true});
    const original = f.client.newSubmission({nonce: 'native-original'});
    await writeFile(join(f.root, 'connection.json'), JSON.stringify({mode: 'remote', owner: 'remote',
      consentRefs: [], runners: [], durability: 'durable'}));
    await writeFile(join(f.root, 'token.txt'), 'fixture-principal', {mode: 0o600});
    await writeFile(join(f.root, 'original.json'), JSON.stringify(original));
    await writeFile(join(f.root, 'query.sql'), 'SELECT 1 AS n');
    for (const [name, bytes] of [['ca.pem', f.certificates.ca], ['cert.pem', f.certificates.cert], ['key.pem', f.certificates.key]]) {
      await writeFile(join(f.root, name), bytes, {mode: 0o600});
    }
    const run = (...args) => promisify(execFile)(process.env.ACTQL_NATIVE_SUBMISSION_CLIENT,
      ['--endpoint', f.endpoint, '--connection-root', f.root, '--connection-file', 'connection.json',
        '--token-root', f.root, '--token-file', 'token.txt', '--http-library',
        process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4',
        '--ca', join(f.root, 'ca.pem'), '--cert', join(f.root, 'cert.pem'), '--key', join(f.root, 'key.pem'), ...args],
      {cwd: f.root, env: {...process.env, PATH: ''}, timeout: 20000});
    await assert.rejects(run('aql', '--program-file', 'query.sql', '--format', 'sql',
      '--submission-ref-file', 'original.json', '--operation-attempt-id', 'native-original-invocation'), error => /SubmissionUnknown submission-ref-file=original.json/u.test(error.stderr));
    const lookedUp = JSON.parse((await run('lookup-submission', '--submission-ref-file', 'original.json')).stdout);
    assert.equal(lookedUp.kind, 'ready');
    assert.deepEqual(lookedUp.submissionRef, original);
    const execution = await f.client.attach(lookedUp.admission.ref);
    assert.equal((await execution.wait({until: 'terminal'})).status, 'succeeded');
    assert.deepEqual(await execution.result('main').all(), [{n: 1}]);
    await f.close(); await f.open();
    const restored = JSON.parse((await run('lookup-submission', '--submission-ref-file', 'original.json')).stdout);
    assert.deepEqual(restored, lookedUp);
    const replay = JSON.parse((await run('aql', '--program-file', 'query.sql', '--format', 'sql',
      '--submission-ref-file', 'original.json')).stdout);
    assert.deepEqual(replay.ref, lookedUp.admission.ref);
    assert.equal(f.computes, 1, 'Native lookup/replay never allocates another Run or Compute');
  });
}
