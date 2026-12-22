import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, type RunReference} from '@actql/node';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as salesforceMoon from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {committedEffectApprovalExit, stopAfterCommittedEffectApproval}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {adoptNativeLocalForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens}
  from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../../../../scripts/test-native-local-source-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import type {publishInstalledSalesforceEffect} from '../host/installed-salesforce-effect.mjs';
import {openAdoptedSalesforceHttps, salesforceLocalPackage} from './adopted-salesforce-source.fixture.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';

const resource = 'Test_Record__c';
const principal = 'operator';
const connection = 'cli';
const realization = 'source-free-values';
const attestation = 'key/initial-host-attestation';

type UpdateHost = Readonly<{directory: string; key: string; cert: string; accountPath: string}>;
const token = 'operator-token';
const secret = async () => 'test-only-secret';
const terminalStates = ['cancelled', 'failed', 'needs_reconciliation', 'succeeded'];

async function openUpdateHost({directory, key, cert, accountPath}: UpdateHost) {
  const account = await readFile(accountPath);
  return openAdoptedSalesforceHttps({directory,
    authenticate: header => header === `Bearer ${token}` ? principal : undefined,
    resolveEffectSecret: secret, authorization: {principal, connection, realization,
      currentAccount: name => name === principal ? account : undefined}}, {key, cert});
}


async function installAdoptedSalesforceUpdate(t: TestContext, loseWriteReplyOnce: boolean) {
  type ProviderRuntime = Parameters<typeof openSalesforceEffectSiteFixture>[1]['salesforceMoon'];
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon: salesforceMoon as typeof salesforceMoon & ProviderRuntime,
    runInvocationCid: 'sha256:' + '1'.repeat(64), dispatchRequestCid: 'sha256:' + '2'.repeat(64), statefulRecords: true, loseWriteReplyOnce});
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-adopted-salesforce-update-')));
  const closeHosts: (() => Promise<void>)[] = [];
  const priorHome = process.env.HOME;
  const priorCa = getCACertificates('default');
  t.after(async () => {
    try {
      for (const close of closeHosts.reverse()) await close();
      if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') t.diagnostic(`Adopted Salesforce UPDATE fixture: ${root}`);
      else await rm(root, {recursive: true, force: true});
    } finally {
      if (priorHome === undefined) delete process.env.HOME;
      else process.env.HOME = priorHome;
      setDefaultCACertificates(priorCa);
    }
  });
  const directory = join(root, 'state');
  const operatorHome = join(root, 'operator');
  const operatorConfig = join(operatorHome, '.config', 'actql');
  await mkdir(operatorConfig, {recursive: true, mode: 0o700});
  await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  process.env.HOME = operatorHome;
  const runtime = fileURLToPath(new URL('./_build/local-runtime', salesforceLocalPackage));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact,
    directory, configuredHttps: true, resultName: 'answer'});
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  account.account_id = 'salesforce-update-rejection';
  const permission = residentSourceFixturePermission;
  const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
  const issuerFile = 'effect-issuer.json';
  await writeFile(join(source, issuerFile), canonicalJson({
    version: 'actql-config/0.1', native: {credential_issuer: {enabled: true,
      issuer_authority: site.credentialAuthorityId, principal, connection,
      max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}},
  }), {mode: 0o600});
  account.entries = [...account.entries,
    {...permission('salesforce-update', resource, 'effect'), outcome: 'delegate',
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    {...permission('salesforce-target-read', resource, 'read'),
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    permission('reviewer-run', 'run', 'resolve'),
    permission('host-attestation', attestation, 'sign'),
    permission('effect-issuer', 'credential/' + site.credentialAuthorityId, 'issue'),
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  const configuration = canonicalJson(account);
  await writeFile(accountPath, configuration, {mode: 0o600});

  const profileFile = 'salesforce-effect.json', siteFile = 'salesforce-site.json';
  const publicationFile = 'salesforce-publication.json';
  await writeFile(join(source, siteFile), canonicalJson({...site,
    journalRoot: join(root, 'credential-journal')}));
  const profile = join(source, profileFile);
  await writeFile(profile, canonicalJson({
    version: 'actql-installed-salesforce-effect/0.1', connectorId: 'crm-main',
    siteProfilePath: join(source, siteFile), publicationPath: join(source, publicationFile),
    accountConfigurationWire: configuration, writes: [{resource, kind: 'update', fields: ['Name']}],
  }));
  const runtimeUrl = new URL(import.meta.resolve('@actql/local-node/runtime'));
  const {publishInstalledEffectProfile}: typeof import('../../../host-node/installed-effect.mjs') =
    await import(new URL('./adapters/host-node/installed-effect.mjs', salesforceLocalPackage).href);
  const published = await publishInstalledEffectProfile(profile, {root: directory, principalId: principal,
    moon: await import(runtimeUrl.href), runtimeUrl, resolveSecret: secret,
    baseEnvironmentWire: await readFile(new URL('./spec/local-check-environment.json', salesforceLocalPackage), 'utf8'),
  }) as Awaited<ReturnType<typeof publishInstalledSalesforceEffect>>;
  const [mapping] = published.mappings;
  assert.ok(mapping);
  const configPath = join(source, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  config.native.local.account_id = account.account_id;
  config.native.local.effect_http_installation = {profile_file: profileFile,
    site_file: siteFile, publication_file: publicationFile, issuer_file: issuerFile};
  config.native.local.initial_host_signing = {principal, connection, resource: attestation};
  config.native.local.installation_files = [
    ...config.native.local.installation_files, profileFile, siteFile, publicationFile, issuerFile, 'host.json',
  ].sort();
  await writeFile(configPath, canonicalJson(config));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const {ca, cert, key} = await fixtureCertificates(root);
  setDefaultCACertificates([...priorCa, ca.toString('utf8')]);
  const hostInput = {directory, accountPath, cert: cert.toString('utf8'), key: key.toString('utf8')};
  const open = async () => {
    const host = await openUpdateHost(hostInput);
    let client: Awaited<ReturnType<typeof host.client>> | undefined;
    const close = async () => {
      try {await client?.close();}
      finally {await host.close();}
    };
    closeHosts.push(close);
    client = await host.client(token);
    return {client, close};
  };
  return {directory, hostInput, mapping, open, org};
}

async function holdAdoptedSalesforceUpdate(t: TestContext, nonce: string, loseWriteReplyOnce = false) {
  const fixture = await installAdoptedSalesforceUpdate(t, loseWriteReplyOnce);
  const {directory, mapping, open, org} = fixture;
  t.after(observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3')));
  const writes = () => org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST');
  const ids = ['a00000000000001', 'a00000000000002'];
  const program = {version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'string', nullable: false}},
        rows: ids.map(id => ({id}))}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects: {save_0: {update: {target: `connector://crm-main/${resource}`, mapping: mapping.mappingRef,
        from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}};
  const first = await open();
  const submissionRef = first.client.newSubmission({nonce});
  const document = JSON.stringify(program);
  const run = await first.client.startSource(document, {format: 'json', submissionRef});
  const deadline = AbortSignal.timeout(12_000);
  let held = await run.status();
  while (held.status !== 'waiting_checkpoint' && !terminalStates.includes(held.status)) {
    await sleep(50, undefined, {signal: deadline});
    held = await run.status();
  }
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.ok(held.checkpoint);
  assert.equal(writes().length, 0);
  await first.close();

  const signingKey = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({algorithm: 'ed25519',
    public_key: publicKey.toString('base64'), version: 'actql-local-signing-public-key/0.1'})).digest('hex');
  const signer = {keyId, reviewerId: principal, authorityScopeCid: run.ref.authorityScopeCid,
    sign: (bytes: Uint8Array) => sign(null, bytes, signingKey)};

  return {...fixture, document, ids, run, held, writes, signer, submissionRef};
}

type UpdateClient = Awaited<ReturnType<typeof connect>>;

async function updateCheckpoint(client: UpdateClient, checkpointId: string, checkpointCid: string) {
  const {items} = await client.checkpoints({checkpointId: checkpointId});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint?.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, checkpointCid);
  assert.equal(checkpoint.phase, 'commit');
  return checkpoint;
}

async function stopAfterApproval(fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>) {
  const {hostInput, run, held, signer, writes} = fixture;
  assert.ok(held.checkpoint);
  const child = fork(fileURLToPath(import.meta.url), ['stop-at-committed-approval']);
  const closed = once(child, 'close');
  let reviewer: UpdateClient | undefined;
  try {
    const listening = Promise.race([
      once(child, 'message').then(([message]) => message as {endpoint: string}),
      closed.then(exit => {throw new Error(`Salesforce approval Host stopped before listening: ${exit}`);}),
    ]);
    child.send({host: hostInput, ref: run.ref});
    const {endpoint} = await listening;
    reviewer = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
    const attached = await reviewer.attach(run.ref);
    const waiting = await attached.status();
    assert.equal(waiting.run_id, held.run_id);
    assert.deepEqual(waiting.checkpoint, held.checkpoint);
    const checkpoint = await updateCheckpoint(reviewer, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const client = reviewer;
    // The child loses the reply after COMMIT, before the Run claims dispatch.
    let signed: Parameters<UpdateClient['resolveCheckpoints']>[0] | undefined;
    await assert.rejects(client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}), error => {
      const reply = error as {code?: string; signed?: Parameters<UpdateClient['resolveCheckpoints']>[0]};
      assert.equal(reply.code, 'ResolutionUnknown');
      assert.ok(reply.signed);
      signed = reply.signed;
      return true;
    });
    assert.deepEqual(await closed, [committedEffectApprovalExit, null]);
    assert.deepEqual(writes(), []);
    assert.ok(signed);
    return signed;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
    await reviewer?.close();
  }
}

if (process.argv[2] === 'stop-at-committed-approval') {
  const [{host, ref}] = await once(process, 'message') as [{host: UpdateHost; ref: RunReference}];
  const listening = await openUpdateHost(host);
  stopAfterCommittedEffectApproval(host.directory, ref.runDefinitionCid);
  process.send!({endpoint: listening.endpoint});
  await once(process, 'disconnect');
  throw new Error('The Salesforce Host did not stop on the original approval COMMIT');
} else {
  test('a rejected Salesforce Effect Set writes nothing', async t => {
    const {directory, held, open, run, signer, writes} = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-rejected');
    assert.ok(held.checkpoint);
    const reviewing = await open();
    const checkpoint = await updateCheckpoint(reviewing.client,
      held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const answer = await reviewing.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
    assert.deepEqual(answer.results.map(result => result.status), ['committed']);
    assert.equal(writes().length, 0);
    await reviewing.close();

    const reopened = await open();
    const saved = await reopened.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const rejected = await saved.status();
    assert.ok(['failed', 'cancelled'].includes(rejected.status), JSON.stringify(rejected));
    const retry = await reopened.client.resolveCheckpoints(answer.signed);
    assert.deepEqual(retry.results.map(result => result.status), ['duplicate']);
    const conflict = await reopened.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
    assert.deepEqual(conflict.results, [{checkpointCid: checkpoint.checkpointCid,
      status: 'conflicting', reason: 'CheckpointResolutionConflict'}]);
    assert.deepEqual(await saved.status(), rejected);
    assert.equal(writes().length, 0);
    await reopened.close();
    await assertNoLegacyModelDatabases(directory);
  });

  test('an approved Salesforce Effect Set resumes after a restart and publishes once', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-restored');
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    const second = await open();
    const original = await second.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.equal((await original.status()).run_id, held.run_id);
    assert.deepEqual(writes(), []);
    await original.reconcile();
    const terminal = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
    assert.equal(terminal.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path}) => [method, path]), ids.map(id =>
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`]));
    assert.deepEqual(await original.result('answer').all(), ids.map(id => ({id})));
    const providerRequests = org.seen.length;
    const repeated = await second.client.startSource(document, {format: 'json', submissionRef});
    assert.deepEqual(repeated.ref, run.ref);
    const replay = await second.client.resolveCheckpoints(signed);
    assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
    assert.equal(writes().length, 2);
    await second.close();

    const cold = await open();
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const state = await saved.status();
    assert.equal(state.run_id, terminal.run_id);
    assert.equal(state.revision, terminal.revision);
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(await saved.result('answer').all(), ids.map(id => ({id})));
    assert.equal(writes().length, 2);
    await cold.close();
    assert.equal(org.seen.length, providerRequests);
    await assertNoLegacyModelDatabases(directory);
  });

  test('a lost Salesforce UPDATE reply preserves the same Run without resending', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-lost', true);
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    assert.ok(held.checkpoint);
    const signed = await stopAfterApproval(fixture);
    let providerRequests: number | undefined;
    for (let restart = 0; restart < 2; restart++) {
      const host = await open();
      const beforeReopen = org.seen.length;
      const original = await host.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      if (restart === 0) {
        // A lost transport reply can leave reconciliation unconfirmed at the
        // call boundary. Read the original Run to establish its durable state.
        await original.reconcile().catch((issue: {code?: string}) => {
          if (issue?.code !== 'RunStateObservationUnavailable') throw issue;
        });
      }
      const afterReconcile = org.seen.length;
      const state = await original.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.result_available, false);
      await assert.rejects(original.result('answer').all());
      const found = await host.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const duplicates = await host.client.resolveCheckpoints(signed);
      assert.deepEqual(duplicates.results.map(result => result.status), ['duplicate']);
      const repeated = await host.client.startSource(document, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      assert.deepEqual(writes().map(({method, path}) => [method, path]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`],
      ]);
      await host.close();
      assert.equal(org.seen.length, afterReconcile);
      if (providerRequests !== undefined) {
        assert.equal(beforeReopen, providerRequests);
        assert.equal(org.seen.length, providerRequests);
      }
      providerRequests = org.seen.length;
    }
    await assertNoLegacyModelDatabases(directory);
  });
}
