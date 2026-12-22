import assert from 'node:assert/strict';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as salesforceMoon from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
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

async function installAdoptedSalesforceUpdate(t: TestContext) {
  type ProviderRuntime = Parameters<typeof openSalesforceEffectSiteFixture>[1]['salesforceMoon'];
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon: salesforceMoon as typeof salesforceMoon & ProviderRuntime,
    runInvocationCid: 'sha256:' + '1'.repeat(64), dispatchRequestCid: 'sha256:' + '2'.repeat(64)});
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
  account.entries = [...account.entries,
    {...permission('salesforce-update', resource, 'effect'), outcome: 'delegate',
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    {...permission('salesforce-target-read', resource, 'read'),
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    permission('reviewer-run', 'run', 'resolve'),
    permission('host-attestation', attestation, 'sign'),
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  const configuration = canonicalJson(account);
  await writeFile(accountPath, configuration, {mode: 0o600});

  const profileFile = 'salesforce-effect.json', siteFile = 'salesforce-site.json';
  const publicationFile = 'salesforce-publication.json';
  const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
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
  const secret = async () => 'test-only-secret';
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
    site_file: siteFile, publication_file: publicationFile};
  config.native.local.initial_host_signing = {principal, connection, resource: attestation};
  config.native.local.installation_files = [
    ...config.native.local.installation_files, profileFile, siteFile, publicationFile, 'host.json',
  ].sort();
  await writeFile(configPath, canonicalJson(config));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const {ca, cert, key} = await fixtureCertificates(root);
  setDefaultCACertificates([...priorCa, ca.toString('utf8')]);
  const wire = await readFile(accountPath);
  const open = async () => {
    const host = await openAdoptedSalesforceHttps({directory,
      authenticate: token => token === 'Bearer operator-token' ? principal : undefined,
      resolveEffectSecret: secret, authorization: {principal, connection, realization,
        currentAccount: name => name === principal ? wire : undefined}}, {key, cert});
    let client: Awaited<ReturnType<typeof host.client>> | undefined;
    const close = async () => {
      try {await client?.close();}
      finally {await host.close();}
    };
    closeHosts.push(close);
    client = await host.client('operator-token');
    return {client, close};
  };
  return {directory, mapping, open, org};
}

test('a rejected Salesforce Effect Set writes nothing', async t => {
  const {directory, mapping, open, org} = await installAdoptedSalesforceUpdate(t);
  const verifyOpens = observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3'));
  t.after(verifyOpens);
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
  const run = await first.client.startSource(JSON.stringify(program), {format: 'json',
    submissionRef: first.client.newSubmission({nonce: 'salesforce-set-b'})});
  const deadline = AbortSignal.timeout(12_000);
  let held = await run.status();
  while (!['waiting_checkpoint', 'cancelled', 'failed', 'needs_reconciliation', 'succeeded'].includes(held.status)) {
    await sleep(50, undefined, {signal: deadline});
    held = await run.status();
  }
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.ok(held.checkpoint);
  assert.equal(writes().length, 0);
  await first.close();

  const reviewing = await open();
  const {items} = await reviewing.client.checkpoints({checkpointId: held.checkpoint.checkpoint_id});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint?.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, held.checkpoint.checkpoint_cid);
  const signingKey = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({algorithm: 'ed25519',
    public_key: publicKey.toString('base64'), version: 'actql-local-signing-public-key/0.1'})).digest('hex');
  const signer = {keyId, reviewerId: principal, authorityScopeCid: run.ref.authorityScopeCid,
    sign: (bytes: Uint8Array) => sign(null, bytes, signingKey)};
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
