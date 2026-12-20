// One public Program, real Model/Local driver and installed Salesforce Effect.
// The fixture's HTTPS org records actual HTTP writes; no Run facts, Preview,
// authorization verifier, Checkpoint journal or publication Store are mocked.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync, sign} from 'node:crypto';
import {access, mkdtemp, readFile, readdir, rm, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {connect} from '../../packages/sdk/index.mjs';
import {submittedRequestId} from './fixtures/submitted-request-id.mjs';
import {openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {publishInstalledEffect} from './installed-effect.mjs';
import {createInstalledEffectSite} from './installed-effect-site.mjs';
import {salesforceEffectSiteHooks} from '../connectors/salesforce/host/installed-salesforce-effect-hooks.mjs';
import {installedEffect, accountConfiguration, recordEntry} from
  '../connectors/salesforce/test/installed-salesforce-effect.fixture.mjs';
import {compositionExpectations, compositionProgram, databaseRows, modelConfiguration, publicFixtureEnvironment,
  registerCompositionModel} from '../../scripts/fixtures/composed-infer-effect-input.mjs';
import {installTwoSourceFixtures, loadTwoSourceFixtures, observeTwoSourceProvider} from
  '../../scripts/fixtures/two-source-public-query.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {graphResultDataPolicy} from '../../scripts/fixtures/graph-infer-effect-input.mjs';
import {modelEffectProgram as programFor, modelEffectRows as expectedRows,
  modelEffectWrites as expectedWrites} from '../../scripts/fixtures/model-effect-program.mjs';

const pem = key => key.export({type: key.type === 'private' ? 'pkcs8' : 'spki', format: 'pem'});
const owner = userInfo().username;
const orgId = '00D000000000001EAA';

async function modelEffectFixture(t, {sourceBacked = false, delegatedSources = [],
  configuredEffect = false, includeModel = true, effectPermission = 'delegate',
  failFirstCommit = false, renewAfterCapture = false, renewDuringSourceRead = false,
  broadSources = false, loseEffectReply = false, leaseMs, coldLease, beforeSourceRead} = {}) {
  if (renewAfterCapture || renewDuringSourceRead) t.mock.timers.enable({apis: ['setInterval']});
  const root = await mkdtemp(join(tmpdir(), 'actql-public-model-effect-'));
  const originalCertificates = getCACertificates('default');
  const sessions = new Set();
  t.after(async () => {
    for (const session of [...sessions]) await session.close();
    setDefaultCACertificates(originalCertificates);
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
      await rm(root, {recursive: true, force: true});
    }
  });
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
  const key = await readFile(join(root, 'host.key'));
  const cert = await readFile(join(root, 'host.crt'));
  setDefaultCACertificates([...originalCertificates, cert.toString()]);
  const account = accountConfiguration([
    recordEntry(orgId, 'read'), recordEntry(orgId, 'effect', effectPermission),
    // Host observation and this named Result have their own read tuples.
    // Neither permission approves the Model call or downstream Effect write.
    {entry_id: 'host-run-answer-read', outcome: 'allow', principal: {any_of: [owner]},
      connection: {any_of: ['actql-remote-host']},
      resource: {any_of: sourceBacked ? ['result/classified', 'result/updates', 'run'] : ['result/answer', 'run']},
      operation: {any_of: ['read']}, exclusions: []},
    ...(sourceBacked ? [{entry_id: 'cancel-run', outcome: 'allow', principal: {any_of: [owner]},
      connection: {all: true}, resource: {any_of: ['run']}, operation: {any_of: ['cancel']}, exclusions: []}] : []),
    {entry_id: 'run-acceptance', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {any_of: ['write']}, exclusions: []},
    {entry_id: 'model-invocation', outcome: 'delegate', principal: {all: true},
      connection: {any_of: ['models/composition']}, resource: {all: true},
      operation: {any_of: ['infer']}, exclusions: []},
  ]);
  const installed = await installedEffect(t, {principalId: owner,
    accountConfigurationWire: account,
    ...(sourceBacked ? {connectorId: 'crm-main'} : {}),
    ...(loseEffectReply ? {org: {statefulRecords: true, loseReplyAfterApply: [1]}} : {}),
    writes: [{resource: 'Test_Record__c', kind: 'update', fields: ['Name']}]});
  const directory = join(root, 'state');
  const effectProfilePath = join(installed.root, 'effect-profile.json');
  const resolveEffectSecret = installed.options.resolveSecret;
  let mapping;
  if (configuredEffect) {
    await writeFile(effectProfilePath, JSON.stringify(installed.profile));
    const {mappings} = await publishInstalledEffect({
      directory: join(root, 'publication-authoring'), effectProfilePath, resolveEffectSecret,
    });
    [mapping] = mappings;
    await assert.rejects(access(join(directory, 'state', 'client.sqlite3')), {code: 'ENOENT'});
  }
  const baseEnvironment = JSON.parse(installed.baseEnvironmentWire);
  const model = await modelConfiguration(baseEnvironment);
  let sourceProfilePaths, sourceObserver;
  if (sourceBacked) {
    const duckdb = createRequire(new URL('../connectors/duckdb/node/package.json', import.meta.url))('@duckdb/node-api');
    const fixture = await loadTwoSourceFixtures(fileURLToPath(new URL('./fixtures/two-source', import.meta.url)));
    fixture.rows = {...databaseRows, equal_content: databaseRows.left};
    for (const side of ['left', 'right']) {
      fixture.environments[side] = await publicFixtureEnvironment(fixture.environments[side],
        baseEnvironment.host_policy_profile);
    }
    const sources = await installTwoSourceFixtures({root: join(root, 'sources'), fixture, duckdb});
    const profiles = Object.fromEntries(['left', 'right'].map(side =>
      [side, sources.profiles[broadSources ? `${side}_broad` : side]]));
    sourceProfilePaths = [profiles.left, profiles.right];
    for (const side of delegatedSources) {
      const profile = JSON.parse(await readFile(profiles[side], 'utf8'));
      const sourceAccount = JSON.parse(profile.accountConfigurationWire);
      sourceAccount.entries[0].outcome = 'delegate';
      profile.accountConfigurationWire = JSON.stringify(sourceAccount);
      await writeFile(profiles[side], JSON.stringify(profile));
    }
    sourceObserver = observeTwoSourceProvider(duckdb, sources.databases, beforeSourceRead);
    t.after(() => sourceObserver.restore());
  }
  const reviewer = generateKeyPairSync('ed25519');
  const hostKey = generateKeyPairSync('ed25519');
  const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
    sign: bytes => sign(null, bytes, reviewer.privateKey)};
  const modelInputs = [];
  const observations = [];
  let failedEffectCommit = 0;
  let captureRenewals = 0;
  let sourceReadRenewals = 0;
  const expectedModelInputs = renewAfterCapture ? [200] : [100, 200];
  const approvedProgram = mapping => {
    const program = programFor(mapping);
    if (renewAfterCapture) program.stages[0].steps[0].values.rows.shift();
    return program;
  };
  const afterCapture = step => {
    const duringSourceRead = renewDuringSourceRead && step === 'source_capture_read_admitted' && sourceReadRenewals === 0;
    if (!duringSourceRead && !(renewAfterCapture && step === 'effect_checkpoint_capture_persisted')) return;
    const db = new DatabaseSync(join(root, 'state', 'state', 'client.sqlite3'), {readOnly: true});
    try {
      if (duringSourceRead && db.prepare(
        "SELECT 1 FROM actql_records WHERE namespace='client_source_capture_reservations'").get() === undefined) return;
      const observe = db.prepare("SELECT revision FROM actql_records WHERE namespace='client_runs'");
      const {revision} = observe.get();
      t.mock.timers.tick(1000);
      const renewedRevision = observe.get().revision;
      if (sourceBacked && renewAfterCapture && !duringSourceRead) {
        t.diagnostic(`Source lease renewal during Effect capture: revision ${revision} → ${renewedRevision}`);
      }
      assert.equal(renewedRevision, revision + 1, 'the active claim advances the Run revision exactly once');
      if (duringSourceRead) sourceReadRenewals++;
      else captureRenewals++;
    } finally {
      db.close();
    }
  };
  const writes = () => installed.org.seen.filter(item => ['PATCH', 'POST'].includes(item.method));
  const runtimeSource = await readFile(new URL('./infer-operation.mjs', import.meta.url));
  let advancedColdEffectClock = false;
  const open = async (cold = false, {resumeLeaseMs = leaseMs} = {}) => {
    if (cold && coldLease !== undefined) {
      t.mock.timers.enable({
        apis: coldLease.renew || coldLease.expire ? ['Date', 'setInterval'] : ['Date'],
        now: Date.now(),
      });
    }
    const effect = configuredEffect ? undefined : await installed.load({accountConfigurationWire: account});
    mapping ??= effect?.mappings[0];
    let effectOptions;
    if (effect === undefined) {
      effectOptions = {effectProfilePath, resolveEffectSecret};
    } else {
      const hooks = salesforceEffectSiteHooks(effect);
      const effectInstallation = createInstalledEffectSite({...hooks, privateEvidenceKey: Buffer.alloc(32, 7),
        ...(coldLease === undefined ? {} : {
          leaseMs: coldLease.siteLeaseMs,
          prepareJournalRecovery(facts) {
            if (cold && !advancedColdEffectClock) {
              if (coldLease.renew) {
                // Let the same owner renew on a cadence below the original
                // one-second expiry, then resume beyond that original deadline.
                for (let step = 0; step < 4; step++) t.mock.timers.tick(350);
              } else if (coldLease.expire) {
                // Move the clock past the expiry before the scheduled timer runs.
                t.mock.timers.setTime(Date.now() + 1100);
                t.mock.timers.tick(1);
              } else {
                t.mock.timers.tick(coldLease.advanceMs);
              }
              advancedColdEffectClock = true;
            }
            return hooks.prepareJournalRecovery(facts);
          },
        })});
      effectOptions = {effectInstallation};
    }
    const hostLeaseMs = coldLease === undefined ? resumeLeaseMs : cold ? 1_000 : 60_000;
    const host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer fixture-owner' ? owner : undefined,
      ...effectOptions,
      ...(sourceProfilePaths === undefined ? {} : {sourceProfilePaths}),
      ...(includeModel ? {modelInstallation: model.installation,
      llm: {transport: moon => registerCompositionModel(moon, model.taskCid,
        score => modelInputs.push(score), {installation: model.installation,
          runtimeSource, publicationControl: runtimeCore(moon).publicationControl})}} : {}),
      resultDataPolicy: graphResultDataPolicy,
      authorization: {accountConfiguration: account, ...(hostLeaseMs === undefined ? {} : {leaseMs: hostLeaseMs}),
        ...(renewAfterCapture || renewDuringSourceRead ? {faultInjection: afterCapture} : {}),
        ...(sourceBacked && renewAfterCapture ? {resumeAfterAnswer: false} : {}),
        reviewers: [{keyId: signer.keyId, reviewerId: signer.reviewerId,
          principalId: owner, publicKey: pem(reviewer.publicKey)}], reviewReaders: [owner],
        hostKey: {keyId: 'host-key', privateKey: pem(hostKey.privateKey)},
        ...(failFirstCommit ? {answeringAuthorities: [signer.reviewerId], decide(view) {
          if (view.boundary === 'effect_commit' && failedEffectCommit === 0) {
            failedEffectCommit++;
            assert.equal(writes().length, 0);
            throw new Error('InjectedEffectCommitDecisionFailure');
          }
          return {decision: 'defer', subject: view.subject};
        }} : {}),
        observe: (name, detail) => observations.push({name, detail})}});
    const server = createServer({key, cert}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const client = await connect({mode: 'remote', durability: 'durable', token: 'fixture-owner',
      endpoint: `https://127.0.0.1:${server.address().port}/`});
    let closed = false;
    const session = {client, async close() {
      if (closed) return;
      closed = true;
      await client.close();
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
      await host.close();
      effect?.close();
      sessions.delete(session);
    }};
    sessions.add(session);
    return session;
  };
  installed.onClose(async () => { for (const session of [...sessions]) await session.close(); });
  const waitFor = async (check, boundary = 'Run state') => {
    const deadline = performance.now() + 20_000;
    do {
      const value = await check();
      if (value) return value;
      await new Promise(resolve => setTimeout(resolve, 25));
    } while (performance.now() < deadline);
    // TAP may truncate long Error messages. Emit each event in order to keep the first failure.
    for (const observation of observations) t.diagnostic(JSON.stringify(observation));
    throw new Error(`ModelEffectBoundaryTimeout (${boundary}): ${observations.length} observations recorded`);
  };
  return {root, modelInputs, writes, open, waitFor, signer, sourceObserver, installed,
    failedEffectCommits: () => failedEffectCommit, captureRenewals: () => captureRenewals,
    sourceReadRenewals: () => sourceReadRenewals,
    advancedColdEffectClock: () => advancedColdEffectClock,
    observations,
    expectedModelInputs, providerRequests: () => installed.org.seen.length,
    computationCount: () => observations.filter(({name}) => name === 'effect_computation_completed').length,
    dispatchFailures: () => observations.filter(({name}) => name === 'dispatch_failed')
      .map(({detail: {code, causeCodes, primaryDiagnostic, failureStage}}) => ({
        code, causeCodes, failureStage,
        site: primaryDiagnostic?.kind === 'code_site' ? primaryDiagnostic.message : undefined,
      })),
    program() {
      if (!sourceBacked) return approvedProgram(mapping);
      const program = compositionProgram(mapping.mappingRef);
      if (!includeModel) {
        const stage = program.stages.find(stage => stage.id === 'classify');
        stage.steps = [stage.steps[0], stage.steps[1],
          {derive: {risk: {literal: 'high'}}},
          {filter: {eq: [{field: 'id'}, {literal: 2}]}},
          {select: ['id', 'left_amount', 'right_amount', 'risk'], as: 'ordered'}];
      }
      return program;
    },
  };
}

test('public Model approval leaves downstream Effect writes at zero until its own approval',
  t => checkModelEffect(t));

test('public Model resume reuses a sealed Effect source after one authorization failure',
  t => checkModelEffect(t, {failFirstCommit: true}));

test('public Effect recovery uses the Site default with a short Host lease',
  t => checkModelEffect(t, {coldLease: {advanceMs: 1100}}));

test('public Effect recovery keeps an explicit Site lease after reopening',
  t => checkModelEffect(t, {coldLease: {siteLeaseMs: 120_000, advanceMs: 60_100}}));

test('public Effect recovery renews a live claim without a second send',
  t => checkModelEffect(t, {coldLease: {siteLeaseMs: 1000, renew: true}}));

test('public Effect recovery refuses to renew an expired claim before sending',
  t => checkModelEffect(t, {coldLease: {siteLeaseMs: 1000, expire: true}}));

test('public Model approval publishes the same Run after renewal during Effect capture',
  t => checkModelEffect(t, {renewAfterCapture: true}));

test('the same Run handle observes a directly allowed Effect after Model approval and reopens without replay',
  t => checkModelEffect(t, {effectPermission: 'allow'}));

async function checkModelEffect(t, {effectPermission = 'delegate', failFirstCommit = false,
  renewAfterCapture = false, coldLease} = {}) {
  const {modelInputs, writes, open, waitFor, signer, program, installed, failedEffectCommits, captureRenewals,
    expectedModelInputs, providerRequests, advancedColdEffectClock, observations} = await modelEffectFixture(t, {effectPermission, failFirstCommit,
    renewAfterCapture, coldLease, leaseMs: renewAfterCapture ? 60_000 : failFirstCommit ? 1_000 : undefined});
  let session = await open();
  const submissionRef = session.client.newSubmission({nonce: 'public-model-effect'});
  let run = await session.client.start(program(), {submissionRef});
  const ref = run.ref;
  const modelCheckpoint = await waitFor(async () =>
    (await session.client.checkpoints()).items.find(item => item.kind === 'model_invocation'));
  assert.equal(modelCheckpoint.subject.runDefinitionCid, ref.runDefinitionCid);
  assert.equal((await run.status()).run_id, modelCheckpoint.subject.runId);
  assert.deepEqual(modelInputs, []);
  assert.equal(writes().length, 0);
  const modelAnswer = await session.client.resolveCheckpoints([
    {checkpoint: modelCheckpoint, decision: 'approved'}], {signer});
  assert.equal(modelAnswer.results[0].status, 'committed');
  if (effectPermission === 'allow') {
    const terminal = await waitFor(async () => {
      const state = await run.status();
      return ['queued', 'running', 'resuming', 'waiting_checkpoint'].includes(state.status)
        ? undefined : state;
    });
    assert.equal(terminal.status, 'succeeded');
    assert.equal(terminal.run_id, modelCheckpoint.subject.runId);
    assert.deepEqual(await run.result('answer').all(), expectedRows);
    assert.deepEqual((await session.client.checkpoints()).items, []);
    assert.deepEqual(writes().map(item => ({path: item.path, body: JSON.parse(item.body)})), expectedWrites);
    assert.deepEqual(modelInputs, [100, 200]);
    const providerRequests = installed.org.seen.length;
    await session.close();
    session = await open();
    run = await session.client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const reopened = await run.status();
    assert.equal(reopened.status, 'succeeded');
    assert.equal(reopened.run_id, terminal.run_id);
    const cancellation = await run.cancel({cancelId: 'published-after-direct'});
    assert.equal(cancellation.kind, 'already_satisfied');
    assert.equal(cancellation.cancellation.kind, 'already_terminal');
    assert.deepEqual(await run.lookupCancellation(cancellation.cancellation.cancelRef),
      {kind: 'found', cancellation: cancellation.cancellation});
    assert.equal((await run.status()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), expectedRows);
    assert.deepEqual(modelInputs, [100, 200]);
    assert.equal(installed.org.seen.length, providerRequests);
    await session.close();
    return;
  }
  const effectCheckpoint = await waitFor(async () =>
    (await session.client.checkpoints()).items.find(item => item.kind === 'effect_set'));
  assert.equal(failedEffectCommits(), failFirstCommit ? 1 : 0);
  assert.equal(captureRenewals(), renewAfterCapture ? 1 : 0);
  assert.equal(effectCheckpoint.subject.runId, modelCheckpoint.subject.runId);
  assert.equal(effectCheckpoint.subject.runDefinitionCid, ref.runDefinitionCid);
  assert.notEqual(effectCheckpoint.checkpointCid, modelCheckpoint.checkpointCid);
  assert.notEqual(effectCheckpoint.requiredArtifact.cid, modelCheckpoint.requiredArtifact.cid);
  assert.equal(effectCheckpoint.requiredArtifact.type, 'effect_set_preview');
  assert.ok(effectCheckpoint.requirements.includes('effect_scope_approved'));
  assert.deepEqual(modelInputs, expectedModelInputs);
  assert.equal(writes().length, 0, 'Model approval does not approve Effect writes');
  await assert.rejects(run.result('answer').all());
  const duplicate = await session.client.resolveCheckpoints(modelAnswer.signed);
  assert.equal(duplicate.results[0].status, 'duplicate');
  assert.equal(writes().length, 0, 'A repeated Model resolution still grants no Effect authority');
  await session.close();
  session = await open(true);
  run = await session.client.start(program(), {submissionRef});
  assert.deepEqual(run.ref, ref);
  assert.deepEqual(modelInputs, expectedModelInputs, 'Effect waiting restart must not rerun Model calls');
  assert.equal(writes().length, 0);
  const effectAnswer = await session.client.resolveCheckpoints([
    {checkpoint: effectCheckpoint, decision: 'approved'}],
  {signer: {...signer, authorityScopeCid: ref.authorityScopeCid}});
  assert.equal(effectAnswer.results[0].status, 'committed');
  if (coldLease?.expire) {
    await waitFor(() => observations.find(event => event.name === 'effect_resume_renewal_failed'));
    assert.ok(advancedColdEffectClock());
    const state = await run.status();
    assert.equal(state.status, 'resuming');
    assert.equal(state.run_id, modelCheckpoint.subject.runId);
    await session.close();
    assert.equal(writes().length, 0);
    return;
  }
  const terminal = await waitFor(async () => {
    const state = await run.wait({signal: AbortSignal.timeout(20_000)});
    return ['running', 'resuming'].includes(state.status) ? undefined : state;
  });
  assert.equal(terminal.status, 'succeeded');
  assert.equal(advancedColdEffectClock(), coldLease !== undefined);
  assert.equal(terminal.run_id, modelCheckpoint.subject.runId);
  assert.deepEqual(await run.result('answer').all(), expectedRows);
  assert.deepEqual(writes().map(item => ({path: item.path, body: JSON.parse(item.body)})), expectedWrites);
  assert.deepEqual(modelInputs, expectedModelInputs);
  const again = await session.client.resolveCheckpoints(effectAnswer.signed);
  assert.equal(again.results[0].status, 'duplicate');
  assert.equal(writes().length, 1);
  await session.close();
  if (failFirstCommit) {
    const requests = providerRequests();
    session = await open();
    run = await session.client.attach(ref);
    assert.equal((await run.status()).run_id, terminal.run_id);
    assert.deepEqual(await run.result('answer').all(), expectedRows);
    assert.equal(providerRequests(), requests);
    assert.equal(writes().length, 1);
    await session.close();
  }
}

function sourceCustody(root, runId) {
  const db = new DatabaseSync(join(root, 'state', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const row = db.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'client_source_capture_reservations' AND record_key = ?`).get(runId);
    const capacity = db.prepare(`SELECT reserved_bytes AS bytes, reserved_objects AS objects
      FROM actql_capacity_usage WHERE namespace = 'client_model_resource_cut'`).get();
    return {reservation: row === undefined ? undefined : Buffer.from(row.body),
      bytes: capacity?.bytes ?? 0, objects: capacity?.objects ?? 0};
  } finally { db.close(); }
}

for (const cancellation of ['run', 'request', 'lost-commit']) {
  test(`public Source and Model: ${cancellation} cancellation releases a waiting Model's Source reservation`, async t => {
    const {root, modelInputs, writes, open, waitFor, program} = await modelEffectFixture(t, {sourceBacked: true});
    let loseCommitReply = false;
    let faults = 0;
    if (cancellation === 'lost-commit') {
      const exec = DatabaseSync.prototype.exec;
      t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
        const result = exec.call(this, sql);
        if (loseCommitReply && faults === 0 && sql === 'COMMIT' &&
            this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() &&
            this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_request_cancellations' LIMIT 1").get()) {
          faults++;
          throw new Error('lost committed request cancellation acknowledgement');
        }
        return result;
      });
    }
    const {client} = await open();
    const run = await client.start(program(), {submissionRef: client.newSubmission({nonce: `cancel-model-${cancellation}`})});
    const checkpoint = await waitFor(async () => (await client.checkpoints()).items.find(item => item.kind === 'model_invocation'));
    const runId = checkpoint.subject.runId;
    const held = sourceCustody(root, runId);
    assert.ok(held.reservation);
    const requestId = submittedRequestId(run);

    if (cancellation === 'run') {
      const receipt = await run.cancel();
      assert.equal(receipt.kind, 'accepted');
      assert.deepEqual(receipt.cancellation.ref, run.ref);
    } else if (cancellation === 'request') {
      const receipt = await client.cancelRequest(requestId);
      assert.equal(receipt.kind, 'accepted');
      assert.deepEqual(receipt.ref, run.ref);
    } else {
      const before = await run.status();
      loseCommitReply = true;
      try {
        await assert.rejects(client.cancelRequest(requestId), {code: 'CancellationUnknown', requestId});
        assert.equal(faults, 1);
      } finally {
        loseCommitReply = false;
      }
      const stopped = await run.status();
      assert.equal(stopped.status, 'cancelled');
      assert.equal(stopped.control.revision, before.control.revision + 1);
      const original = await client.cancelRequest(requestId);
      assert.equal(original.kind, 'already_terminal');
      assert.equal(original.requestId, requestId);
      assert.deepEqual(original.ref, run.ref);
      assert.equal(original.revision, stopped.control.revision);
      assert.deepEqual((await run.status()).control, stopped.control);
    }

    const stopped = await waitFor(async () => {
      const state = await run.status();
      return state.status === 'cancelled' ? state : undefined;
    });
    assert.equal(stopped.run_id, runId);
    assert.deepEqual((await client.checkpoints()).items, []);
    const released = await waitFor(() => {
      const current = sourceCustody(root, runId);
      return current.reservation === undefined ? current : undefined;
    }, 'Source capture reservation retirement');
    assert.equal(held.bytes - released.bytes, held.reservation.readUInt32LE(4));
    assert.equal(held.objects - released.objects, held.reservation.readUInt32LE(0));
    assert.deepEqual(modelInputs, []);
    assert.equal(writes().length, 0);
  });
}

for (const [outcome, cancellation] of [['succeeded', undefined], ['cancelled', 'run'], ['cancelled', 'request']]) {
  test(`public Source and Model: Effect ${outcome}${cancellation === 'request' ? ' by request ID' : ''} releases captured input before Host close`, async t => {
    const {root, modelInputs, writes, open, waitFor, signer, program, sourceObserver} =
      await modelEffectFixture(t, {sourceBacked: true, leaseMs: outcome === 'cancelled' ? 1_000 : undefined});
    const {client} = await open();
    const run = await client.start(program(), {submissionRef: client.newSubmission({nonce: `source-model-effect-${outcome}`})});
    const checkpoint = kind => waitFor(async () => (await client.checkpoints()).items.find(item => item.kind === kind));
    const model = await checkpoint('model_invocation');
    const runId = model.subject.runId;
    const sourceReads = () => {
      const {sourceReadSessions, sourceReadCommands, sourceProviderOpens} = sourceObserver.snapshot();
      return {sourceReadSessions, sourceReadCommands, sourceProviderOpens};
    };
    const beforeModel = sourceReads();
    assert.equal(beforeModel.sourceReadSessions, 2);
    assert.deepEqual(modelInputs, []);
    assert.equal(writes().length, 0);
    const modelAnswer = await client.resolveCheckpoints([{checkpoint: model, decision: 'approved'}], {signer});
    assert.equal(modelAnswer.results[0].status, 'committed');
    const effect = await checkpoint('effect_set');
    assert.equal(effect.subject.runId, runId);
    assert.deepEqual(modelInputs, compositionExpectations.modelInputs);
    assert.equal(writes().length, 0);
    assert.deepEqual(sourceReads(), beforeModel);

    const held = sourceCustody(root, runId);
    const {reservation} = held;
    assert.ok(reservation);
    assert.equal(reservation.readUInt32LE(0), 2);
    const directory = join(root, 'state', 'checkpoints');
    const capture = join(directory, 'attempts', `effect-${runId}.json`);
    const ledger = JSON.parse(await readFile(capture, 'utf8'));
    assert.equal(ledger.holdings.length, 2);
    const originals = await Promise.all(ledger.holdings.map(async item => {
      const holding = join(directory, 'private-store', 'physical-holdings', `${item.holding_cid.slice(7)}.json`);
      const original = JSON.parse(await readFile(holding, 'utf8'));
      assert.equal(original.objects.length, 1);
      const object = join(directory, 'private-store', 'objects', original.objects[0].cid.slice(7));
      return {holding, object, bytes: (await stat(object)).size};
    }));
    assert.equal(reservation.readUInt32LE(4), originals.reduce((bytes, original) => bytes + original.bytes, 0));

    if (outcome === 'succeeded') {
      const answer = await client.resolveCheckpoints([{checkpoint: effect, decision: 'approved'}],
        {signer: {...signer, authorityScopeCid: run.ref.authorityScopeCid}});
      assert.equal(answer.results[0].status, 'committed');
    } else if (cancellation === 'run') {
      assert.equal((await run.cancel()).kind, 'accepted');
    } else {
      const receipt = await client.cancelRequest(submittedRequestId(run));
      assert.equal(receipt.kind, 'accepted');
      assert.deepEqual(receipt.ref, run.ref);
    }
    const terminal = await waitFor(async () => {
      const state = await run.status();
      return state.status === outcome ? state : undefined;
    });
    assert.equal(terminal.run_id, runId);
    if (outcome === 'succeeded') {
      assert.deepEqual(await run.result('updates').all(), compositionExpectations.updates);
    }
    const released = await waitFor(() => {
      const current = sourceCustody(root, runId);
      return current.reservation === undefined ? current : undefined;
    }, 'Source capture reservation retirement');
    assert.equal(held.bytes - released.bytes, reservation.readUInt32LE(4));
    assert.equal(held.objects - released.objects, reservation.readUInt32LE(0));
    for (const path of [capture, ...originals.flatMap(({holding, object}) => [holding, object])]) {
      await waitFor(async () => access(path).then(() => false, error => {
        if (error.code !== 'ENOENT') throw error;
        return true;
      }));
    }
    assert.deepEqual(sourceReads(), beforeModel);
    assert.deepEqual(modelInputs, compositionExpectations.modelInputs);
    assert.deepEqual(writes().map(item => ({id: item.path.split('/').at(-1), body: JSON.parse(item.body)})),
      outcome === 'succeeded' ? compositionExpectations.writes : []);
    t.diagnostic(`Source capacity before and after retirement: ${held.bytes} → ${released.bytes} bytes, ` +
      `${held.objects} → ${released.objects} objects`);
  });
}

for (const {title, includeModel, immediate, renewAfterCapture, broadSources, loseEffectReply} of [
  {title: 'public Source approval survives reopen and still requires separate Model and Effect approvals', includeModel: true},
  {title: 'public approval of two Sources survives reopen before a separate Effect approval', includeModel: false},
  {title: 'public cold Source approval reaches Effect approval after renewal during capture',
    includeModel: false, renewAfterCapture: true},
  {title: 'public cold second Source approval preserves the first Broad capture',
    includeModel: false, broadSources: true},
  {title: 'public Source approval preserves an Effect with a lost reply across reopen',
    includeModel: false, immediate: true, loseEffectReply: true},
  {title: 'public Source and Model approvals permit one immediate Effect after cold reopen', includeModel: true, immediate: true},
  {title: 'public two Source approvals permit one immediate Effect after cold reopen', includeModel: false, immediate: true},
]) test(title, async t => {
  const bothSourcesDeferred = !includeModel && !renewAfterCapture && !broadSources && !loseEffectReply;
  const renewDuringSourceRead = bothSourcesDeferred && !immediate;
  const {root, modelInputs, writes, open, waitFor, sourceObserver, signer, program, sourceReadRenewals,
    captureRenewals, computationCount, observations} =
    await modelEffectFixture(t, {sourceBacked: true, delegatedSources: bothSourcesDeferred ? ['left', 'right'] : ['right'],
      configuredEffect: true, includeModel, effectPermission: immediate ? 'allow' : 'delegate',
      renewDuringSourceRead, renewAfterCapture, broadSources, loseEffectReply});
  let session = await open();
  const submissionRef = session.client.newSubmission({nonce: 'delegated-right-source'});
  let run = await session.client.start(program(), {submissionRef});
  const ref = run.ref;
  const reopen = async () => {
    await session.close();
    session = await open();
    run = await session.client.start(program(), {submissionRef});
    assert.deepEqual(run.ref, ref);
  };
  const checkpoint = (kind, after) => waitFor(async () => {
    const {items} = await session.client.checkpoints();
    const item = items.find(row => row.kind === kind && row.checkpointCid !== after);
    if (item !== undefined) return item;
    const state = await run.status();
    assert.ok(!['failed', 'cancelled', 'succeeded'].includes(state.status), JSON.stringify(state));
  }, kind);
  const approval = (item, options = signer) => session.client.resolveCheckpoints(
    [{checkpoint: item, decision: 'approved'}], {signer: options});
  const reads = () => sourceObserver.snapshot().sourceReadCommands.map(({database}) => database.split('/').at(-1));
  const first = await checkpoint('read_access');
  let source = first;
  assert.equal(source.subject.runDefinitionCid, ref.runDefinitionCid);
  if (bothSourcesDeferred) {
    assert.deepEqual(reads(), []);
    await reopen();
    assert.equal((await approval(first)).results[0].status, 'committed');
    source = await checkpoint('read_access', first.checkpointCid);
    assert.equal(source.subject.runId, first.subject.runId);
  }
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.deepEqual(modelInputs, []);
  assert.equal(writes().length, 0);

  await reopen();
  assert.equal((await approval(source)).results[0].status, 'committed');
  if (renewAfterCapture) await reopen();
  let effect;
  if (includeModel) {
    const model = await checkpoint('model_invocation');
    assert.equal(model.subject.runId, source.subject.runId);
    assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
    assert.deepEqual(modelInputs, []);
    assert.equal(writes().length, 0);
    await reopen();
    const restoredModel = await checkpoint('model_invocation');
    assert.equal(restoredModel.checkpointCid, model.checkpointCid);
    assert.deepEqual(restoredModel.subject, model.subject);
    assert.deepEqual(restoredModel.requiredArtifact, model.requiredArtifact);
    assert.deepEqual(modelInputs, []);
    assert.equal((await approval(restoredModel)).results[0].status, 'committed');
    if (!immediate) {
      const pendingEffect = await checkpoint('effect_set');
      await reopen();
      effect = await checkpoint('effect_set');
      assert.equal(effect.checkpointCid, pendingEffect.checkpointCid);
      assert.deepEqual(effect.subject, pendingEffect.subject);
      assert.deepEqual(effect.requiredArtifact, pendingEffect.requiredArtifact);
    }
  } else if (!immediate) {
    effect = await checkpoint('effect_set');
    assert.equal(sourceReadRenewals(), renewDuringSourceRead ? 1 : 0);
    assert.equal(captureRenewals(), renewAfterCapture ? 1 : 0);
    await reopen();
  }
  const expectedModelInputs = includeModel ? compositionExpectations.modelInputs : [];
  if (!immediate) {
    assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
    assert.equal(effect.subject.runId, source.subject.runId);
    assert.deepEqual(modelInputs, expectedModelInputs);
    assert.equal(writes().length, 0);
    assert.equal((await approval(effect, {...signer, authorityScopeCid: ref.authorityScopeCid})).results[0].status,
      'committed');
    if (renewAfterCapture) await reopen();
  }
  const terminal = await waitFor(async () => {
    const state = await run.status();
    return ['failed', 'cancelled', 'succeeded', 'needs_reconciliation'].includes(state.status) ? state : undefined;
  }, 'Source, Model and Effect completion');
  const expectedStatus = loseEffectReply ? 'needs_reconciliation' : 'succeeded';
  assert.equal(terminal.status, expectedStatus, JSON.stringify(terminal));
  assert.equal(terminal.run_id, source.subject.runId);
  if (immediate) assert.deepEqual((await session.client.checkpoints()).items, []);
  if (broadSources) {
    const selections = observations.filter(({name}) => name === 'acquisition_completed')
      .map(({detail}) => detail.acquisition.selection.selectedCandidate);
    assert.deepEqual(selections, ['broadQuery', 'broadQuery']);
  }
  await reopen();
  const reopened = await run.status();
  assert.equal(reopened.status, expectedStatus);
  if (loseEffectReply) assert.equal(reopened.result_available, false);
  else assert.deepEqual(await run.result('updates').all(), compositionExpectations.updates);
  if (broadSources || loseEffectReply) assert.equal(computationCount(), 1);
  assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
  assert.deepEqual(modelInputs, expectedModelInputs);
  assert.deepEqual(writes().map(item => ({id: item.path.split('/').at(-1), body: JSON.parse(item.body)})),
    compositionExpectations.writes);
  const files = await readdir(join(root, 'state'), {recursive: true});
  assert.deepEqual(files.filter(name => name.endsWith('.sqlite3')).sort(),
    [join('publication', '.actql-publication-owner.sqlite3'), join('state', 'client.sqlite3')]);
});

for (const cancellation of ['run', 'request']) {
  test(`public ${cancellation} cancellation stops a claimed Source before downstream Effect dispatch`,
    {timeout: 60000}, async t => {
    const hold = Promise.withResolvers();
    let entered = false;
    const {root, writes, open, waitFor, signer, program} = await modelEffectFixture(t, {
      sourceBacked: true, delegatedSources: ['right'], configuredEffect: true,
      includeModel: false, effectPermission: 'allow',
      async beforeSourceRead({database}) {
        if (database.split('/').at(-1) !== 'right.duckdb') return;
        entered = true;
        await hold.promise;
      },
    });
    let session = await open();
    let run = await session.client.start(program(), {
      submissionRef: session.client.newSubmission({nonce: `cancel-claimed-source-${cancellation}`}),
    });
    const {ref} = run;
    const checkpoint = await waitFor(async () =>
      (await session.client.checkpoints()).items.find(item => item.kind === 'read_access'), 'Source approval');
    const originalClaim = () => {
      const journal = new DatabaseSync(join(root, 'state', 'state', 'client.sqlite3'), {readOnly: true});
      try {
        const records = journal.prepare(
          "SELECT body FROM actql_records WHERE namespace = 'client_runs'",
        ).all();
        assert.equal(records.length, 1);
        const checkpointOriginal = JSON.parse(JSON.parse(Buffer.from(records[0].body)).checkpoint);
        assert.equal(JSON.parse(checkpointOriginal.checkpoint).checkpoint_cid, checkpoint.checkpointCid);
        return JSON.parse(checkpointOriginal.resume_intent);
      } finally { journal.close(); }
    };
    let claimed;
    try {
      const answer = await session.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
      assert.equal(answer.results[0].status, 'committed');
      await waitFor(() => entered, 'claimed Source reaches the physical reader');
      claimed = originalClaim();
      assert.equal(claimed.state, 'claimed');
      const requestId = submittedRequestId(run);
      const receipt = cancellation === 'run' ? await run.cancel() : await session.client.cancelRequest(requestId);
      assert.equal(receipt.kind, 'accepted', JSON.stringify(receipt));
      assert.deepEqual(cancellation === 'run' ? receipt.cancellation.ref : receipt.ref, ref);
      const beforeStop = await run.status();
      assert.equal(beforeStop.run_id, checkpoint.subject.runId);
      assert.equal(beforeStop.control.cancellation_requested, true);
      assert.notEqual(beforeStop.control.physical_stop, 'confirmed');
      assert.equal(originalClaim().state, 'claimed');
      assert.equal(writes().length, 0);
    } finally { hold.resolve(); }
    const stopped = await waitFor(async () => {
      const state = await run.status();
      return state.status === 'cancelled' && state.control.physical_stop === 'confirmed' ? state : undefined;
    }, 'claimed Source cancellation reaches the stopped outcome');
    assert.equal(stopped.run_id, checkpoint.subject.runId);
    const completed = originalClaim();
    assert.equal(completed.state, 'completed');
    assert.equal(completed.claimant, claimed.claimant);
    assert.equal(completed.generation, claimed.generation);
    await session.close();
    session = await open();
    run = await session.client.attach(ref);
    assert.deepEqual(await run.status(), stopped);
    assert.equal(writes().length, 0);
  });
}

test('a reopened Host resumes an approved Source after the saved lease expires', async t => {
  const {root, writes, open, waitFor, sourceObserver, signer, program} =
    await modelEffectFixture(t, {sourceBacked: true, delegatedSources: ['right'],
      configuredEffect: true, includeModel: false, effectPermission: 'allow'});
  const journalPath = join(root, 'state', 'state', 'client.sqlite3');
  const reads = () => sourceObserver.snapshot().sourceReadCommands.map(({database}) => database.split('/').at(-1));
  // Stop the resume between its durable claim and the snapshot that opens
  // that claim for physical reads. The previous Host leaves the lease intact.
  let approvedCheckpoint, leaseExpiresAt, interrupted = false;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
    const own = approvedCheckpoint !== undefined && this.location() === journalPath;
    if (own && leaseExpiresAt !== undefined && !interrupted && sql === 'BEGIN') {
      interrupted = true;
      throw new Error('Test interrupted the saved Source resume before its first read');
    }
    exec.call(this, sql);
    if (!own || sql !== 'COMMIT' || leaseExpiresAt !== undefined) return;
    const row = this.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
    const saved = JSON.parse(JSON.parse(Buffer.from(row.body)).checkpoint);
    const intent = JSON.parse(saved.resume_intent);
    if (intent?.state !== 'claimed') return;
    assert.equal(JSON.parse(saved.checkpoint).checkpoint_cid, approvedCheckpoint);
    leaseExpiresAt = Number(intent.lease_expires_ms);
  });
  const first = await open(false, {resumeLeaseMs: 1_000});
  const run = await first.client.start(program(), {
    submissionRef: first.client.newSubmission({nonce: 'approved-source-saved-lease'}),
  });
  const checkpoint = await waitFor(async () =>
    (await first.client.checkpoints()).items.find(item => item.kind === 'read_access'), 'Source approval');
  assert.equal(checkpoint.subject.runDefinitionCid, run.ref.runDefinitionCid);
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.equal(writes().length, 0);

  const realNow = Date.now;
  t.mock.timers.enable({apis: ['Date'], now: realNow()});
  approvedCheckpoint = checkpoint.checkpointCid;
  const answer = await first.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
  assert.equal(answer.results[0].status, 'committed');
  await waitFor(() => interrupted, 'interrupted Source resume after saving the claim');
  assert.ok(leaseExpiresAt > Date.now());
  await first.close();
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.equal(writes().length, 0);

  // Keep the lease active through startup and its first recovery attempt.
  // Restore wall time on the same Host after the real expiry so the
  // provider's credential checks use their normal clock.
  t.mock.timers.setTime(leaseExpiresAt - 100);
  const reopened = await open();
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  const before = await attached.status();
  assert.equal(before.run_id, checkpoint.subject.runId);
  assert.equal(before.status, 'resuming');
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.equal(writes().length, 0);

  await delay(Math.max(1_000, leaseExpiresAt - realNow()));
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.equal(writes().length, 0);
  t.mock.timers.reset();
  const terminal = await waitFor(async () => {
    const state = await attached.status();
    return ['failed', 'cancelled', 'succeeded', 'needs_reconciliation'].includes(state.status) ? state : undefined;
  }, 'approved Source after its saved lease expires');
  assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
  assert.equal(terminal.run_id, checkpoint.subject.runId);
  assert.deepEqual(await attached.result('updates').all(), compositionExpectations.updates);
  await reopened.close();
  assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
  assert.deepEqual(writes().map(item => ({id: item.path.split('/').at(-1), body: JSON.parse(item.body)})),
    compositionExpectations.writes);
});

test('public Source approval resumes an immediately allowed Effect on the same Run', async t => {
  const {root, modelInputs, writes, open, waitFor, sourceObserver, signer, program, installed, computationCount, dispatchFailures} =
    await modelEffectFixture(t, {sourceBacked: true, delegatedSources: ['right'], configuredEffect: true,
      includeModel: false, effectPermission: 'allow'});
  let session = await open();
  let run = await session.client.start(program(), {
    submissionRef: session.client.newSubmission({nonce: 'delegated-source-immediate-effect'}),
  });
  const ref = run.ref;
  const reads = () => sourceObserver.snapshot().sourceReadCommands.map(({database}) => database.split('/').at(-1));
  const source = await waitFor(async () => {
    const {items} = await session.client.checkpoints();
    const waiting = items.find(item => item.kind === 'read_access');
    if (waiting !== undefined) return waiting;
    const state = await run.status();
    assert.ok(!['failed', 'cancelled', 'succeeded', 'needs_reconciliation'].includes(state.status),
      JSON.stringify({state, failures: dispatchFailures()}));
  }, 'Source approval');
  assert.equal(source.subject.runDefinitionCid, ref.runDefinitionCid);
  assert.deepEqual(reads(), ['left.duckdb']);
  assert.equal(writes().length, 0);

  await session.close();
  session = await open();
  run = await session.client.attach(ref);
  const answer = await session.client.resolveCheckpoints([{checkpoint: source, decision: 'approved'}], {signer});
  assert.equal(answer.results[0].status, 'committed');
  const terminal = await waitFor(async () => {
    const state = await run.status();
    return ['failed', 'cancelled', 'succeeded', 'needs_reconciliation'].includes(state.status) ? state : undefined;
  }, 'immediately allowed Effect');
  assert.equal(terminal.status, 'succeeded', JSON.stringify({terminal, failures: dispatchFailures()}));
  assert.equal(terminal.run_id, source.subject.runId);
  assert.deepEqual((await session.client.checkpoints()).items, []);
  assert.deepEqual(await run.result('classified').all(), compositionExpectations.classified.filter(({id}) => id === 2));
  assert.deepEqual(await run.result('updates').all(), compositionExpectations.updates);
  assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
  assert.deepEqual(modelInputs, []);
  assert.deepEqual(writes().map(item => ({id: item.path.split('/').at(-1), body: JSON.parse(item.body)})),
    compositionExpectations.writes);
  assert.equal(computationCount(), 1);

  const providerRequests = installed.org.seen.length;
  await session.close();
  session = await open();
  run = await session.client.attach(ref);
  assert.deepEqual(run.ref, ref);
  const reopened = await run.status();
  assert.equal(reopened.status, 'succeeded');
  assert.equal(reopened.run_id, terminal.run_id);
  assert.deepEqual(await run.result('classified').all(), compositionExpectations.classified.filter(({id}) => id === 2));
  assert.deepEqual(await run.result('updates').all(), compositionExpectations.updates);
  assert.deepEqual(reads(), ['left.duckdb', 'right.duckdb']);
  assert.deepEqual(modelInputs, []);
  assert.equal(installed.org.seen.length, providerRequests);
  assert.equal(computationCount(), 1);
  const files = await readdir(join(root, 'state'), {recursive: true});
  assert.deepEqual(files.filter(name => name.endsWith('.sqlite3')).sort(),
    [join('publication', '.actql-publication-owner.sqlite3'), join('state', 'client.sqlite3')]);
});
