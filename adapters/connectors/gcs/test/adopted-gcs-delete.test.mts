import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readCommittedEffectReceipts} from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, readFile, realpath, rm, mkdtemp, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {Client, Execution} from '@actql/sdk';
import * as gcs from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {gcsSourceFixtureData, gcsSourceFixtureEnvironment} from '../../../../scripts/fixtures/gcs-source-environment.mjs';
import {gcsFixtureReadLimits} from './gcs-source-declaration.fixture.mjs';
import {approveDelete, deleteInNewProcess, openGcsHttps, openGcsLocal, providerHostname,
  redirectProviderSocket, type GcsHost} from './adopted-gcs-delete-process.fixture.mjs';

const principal = 'operator', clientConnection = 'cli', connection = 'gcs:project/bucket';
const authority = 'gcs-effect-fixture-issuer', alias = 'GCS_EFFECT_FIXTURE_TOKEN';
const resource = 'objects', target = 'connector://exports/objects', name = 'in/e\u0301%2F.csv';
const path = '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv';
const conditionalPath = path + '?generation=9007199254740993&ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2';
const before = '{"bucket":"bucket","name":"in/é%2F.csv","generation":"9007199254740993","metageneration":"2","size":"7"}';
const cid = (value: string) => 'sha256:' + createHash('sha256').update(value).digest('hex');
const terminalStates = ['succeeded', 'failed', 'needs_reconciliation', 'cancelled'];

async function publicationOriginal(siteProfilePath: string, accountConfigurationWire: string, withSource = false) {
  const sourceProfile = {
    version: 'actql-installed-gcs-source/0.1', connectorId: 'exports', project: 'project', bucket: 'bucket',
    prefix: 'in/', mediaType: 'text/csv', siteProfilePath, accountConfigurationWire,
    limits: {...gcsFixtureReadLimits},
  };
  const original = gcsSourceFixtureData(sourceProfile);
  const declaration = withSource ? original.catalog : original.declared;
  const catalogCid = declaration.catalog_cid;
  const binding = checked(gcs.gcsObjectMutationBinding('delete', sourceProfile.bucket, sourceProfile.prefix,
    catalogCid, cid('GCS publication construction'), cid('GCS Mapping construction'),
    ['storage.objects.delete', 'storage.objects.get'], 8192, 1000, 12, 16, 4096, 8192, 16384));
  const mappingWire = checked(gcs.gcsObjectMutationMappingJson(binding, JSON.stringify(declaration),
    sourceProfile.connectorId, 65536, 8192, 64));
  assert(typeof mappingWire === 'string');
  const mapping = JSON.parse(mappingWire);
  assert.equal(mapping.target_ref, target);
  assert.equal(mapping.permission_rules[0].effect_kind, 'delete');
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const {wire: publication, evidenceCid: publicationEvidenceCid} =
    declaredSourceFixtureEnvironment(base, declaration, [mappingWire]);
  // First adoption checks the Source Site's declaration. The Effect profile
  // contributes DELETE later through the same Site's retained publication.
  const sourceEnvironment = withSource ? gcsSourceFixtureEnvironment(base, original) : undefined;
  assert(Buffer.byteLength(publication) <= 65536);
  return {publication, catalogCid, publicationEvidenceCid, mappingRef: mapping.mapping_ref, sourceProfile, sourceEnvironment};
}

const nextName = 'in/z.csv';
const nextPath = '/storage/v1/b/bucket/o/in%2Fz.csv';

async function provider(t: TestContext, lost: boolean, twoObjects = false) {
  let applied = false;
  let nextGeneration = '20';
  const exchange = await openHttpsExchangeFixture(t, {
    additionalDnsName: providerHostname,
    routes: [
      {method: 'GET', pathname: path, handle() {
        return applied ? {status: 404} : {status: 200, body: before,
          headers: {'content-encoding': 'identity', 'x-goog-generation': '9007199254740993', 'x-goog-metageneration': '2'}};
      }},
      {method: 'DELETE', pathname: path, handle(request) {
        assert.equal(request.authorized, true);
        assert.equal(request.path, conditionalPath);
        assert.equal(request.body, '');
        assert.equal(applied, false);
        applied = true;
        return {status: 204};
      }},
      ...(twoObjects ? [{method: 'GET' as const, pathname: nextPath, handle() {
        return {status: 200,
          body: JSON.stringify({bucket: 'bucket', name: nextName, generation: nextGeneration, metageneration: '1', size: '8'}),
          headers: {'content-encoding': 'identity', 'x-goog-generation': nextGeneration, 'x-goog-metageneration': '1'}};
      }}] : []),
    ],
    faults: lost ? [{method: 'DELETE', pathname: path, kind: 'apply-then-lose-reply'}] : [],
  });
  const socket = {origin: exchange.origin, ca: exchange.ca};
  t.after(redirectProviderSocket(socket, t.mock));
  return {socket, seen: exchange.seen, applied: () => applied, replaceNext: () => { nextGeneration = '21'; }};
}

async function installation(t: TestContext, {withSource = false} = {}) {
  const [{adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest},
    {residentSourceFixturePermission, writeFiniteValuesOperatorFixture}] = await Promise.all([
    import('../../../../scripts/fixtures/native-local-adoption.mjs'),
    import('../../../../scripts/test-native-local-source-result.mjs'),
  ]);
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-adopted-gcs-delete-')));
  const operatorHome = join(root, 'operator');
  const priorHome = process.env.HOME;
  const priorCa = getCACertificates('default');
  const closeHosts: (() => Promise<void>)[] = [];
  t.after(async () => {
    try {
      for (const close of closeHosts.reverse()) await close();
      if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') t.diagnostic(`Adopted GCS DELETE originals at ${root}`);
      else await rm(root, {recursive: true, force: true});
    } finally {
      if (priorHome === undefined) delete process.env.HOME;
      else process.env.HOME = priorHome;
      setDefaultCACertificates(priorCa);
    }
  });
  await mkdir(join(operatorHome, '.config', 'actql'), {recursive: true, mode: 0o700});
  await writeFile(join(operatorHome, '.config', 'actql', 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  process.env.HOME = operatorHome;
  const directory = join(root, 'state');
  const packageRoot = new URL('./', import.meta.resolve('@actql/local-node'));
  const runtime = fileURLToPath(new URL('./_build/local-runtime', packageRoot));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(binary);
  assert.equal(createHash('sha256').update(await readFile(binary)).digest('hex'), artifact.binarySha256);
  const source = await writeFiniteValuesOperatorFixture({directory, artifactDirectory: runtime, artifact,
    resultName: 'answer', configuredHttps: true});
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  account.account_id = 'gcs-delete-public';
  const attestation = 'key/initial-host-attestation';
  const transportAccount = (id: string, operation: 'read' | 'effect') =>
    ({...residentSourceFixturePermission(id, resource, operation), connection: {any_of: [connection]}});
  account.entries = [...account.entries, transportAccount('gcs-object-read', 'read'),
    {...transportAccount('gcs-object-delete', 'effect'), outcome: 'delegate'},
    ...(withSource ? [residentSourceFixturePermission('gcs-source-write', 'row-source-acquired', 'write')] : []),
    residentSourceFixturePermission('gcs-run-review', 'run', 'resolve'),
    residentSourceFixturePermission('gcs-host-attestation', attestation, 'sign'),
    residentSourceFixturePermission('gcs-credential-issue', `credential/${authority}`, 'issue'),
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  const accountConfigurationWire = canonicalJson(account);
  await writeFile(accountPath, accountConfigurationWire, {mode: 0o600});

  const providerKey = join(root, 'gcs-credential.pem');
  const {privateKey} = generateKeyPairSync('ed25519');
  await writeFile(providerKey, privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  const [profileFile, siteFile, publicationFile, issuerFile] =
    ['gcs-effect.json', 'gcs-site.json', 'gcs-publication.json', 'gcs-issuer.json'];
  const siteProfilePath = join(source, siteFile), publicationPath = join(source, publicationFile);
  const site = {
    version: 'actql-installed-gcs-site/0.1', siteKey: 'gcs-delete-fixture', siteGeneration: 1,
    credentialAuthorityId: authority, credentialKeyId: 'gcs-fixture-key', credentialPrivateKeyPath: providerKey,
    environment: 'test', namespaceId: 'gcs-delete', journalRoot: join(root, 'credential-journal'),
    tokenEnvironment: alias,
  };
  const {publication, mappingRef, publicationEvidenceCid, catalogCid, sourceProfile, sourceEnvironment} =
    await publicationOriginal(siteProfilePath, accountConfigurationWire, withSource);
  const profile = {version: 'actql-installed-gcs-effect/0.1',
    connectorId: 'exports', project: 'project', bucket: 'bucket', prefix: 'in/',
    siteProfilePath, publicationPath, accountConfigurationWire, publicationEvidenceCid, catalogCid};
  await Promise.all([
    writeFile(join(source, profileFile), canonicalJson(profile), {mode: 0o600}),
    writeFile(publicationPath, publication, {mode: 0o600}),
    writeFile(siteProfilePath, canonicalJson(site), {mode: 0o600}),
    writeFile(join(source, issuerFile), canonicalJson({version: 'actql-config/0.1', native: {credential_issuer: {
      enabled: true, issuer_authority: authority, principal, connection: clientConnection,
      max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z',
    }}}), {mode: 0o600}),
  ]);
  const configPath = join(source, 'config.json');
  const configuration = JSON.parse(await readFile(configPath, 'utf8'));
  const local = configuration.native.local;
  local.account_id = account.account_id;
  local.effect_http_installation = {profile_file: profileFile, site_file: siteFile,
    publication_file: publicationFile, issuer_file: issuerFile};
  local.initial_host_signing = {principal, connection: clientConnection, resource: attestation};
  if (withSource) {
    assert(sourceEnvironment);
    local.source_file = 'config.json';
    configuration.native.source = {kind: 'https_site', profile_wire: JSON.stringify(sourceProfile), site_file: siteFile};
    configuration.native.check_environment.evidence_bundle_cid = sourceEnvironment.evidenceCid;
    await writeFile(join(source, 'environment.json'), sourceEnvironment.wire, {mode: 0o600});
  }
  local.installation_files = [...local.installation_files, profileFile, siteFile, publicationFile, issuerFile, 'host.json'].sort();
  assert(local.installation_files.length <= 11, JSON.stringify(local.installation_files));
  await writeFile(configPath, canonicalJson(configuration));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const certificates = await fixtureCertificates(root);
  const hostInput: GcsHost = {directory, operatorHome, account: accountConfigurationWire,
    principal, connection: clientConnection, certificates};
  setDefaultCACertificates([...priorCa, certificates.ca.toString('utf8')]);
  let secretUses = 0;
  const resolveEffectSecret = async () => {
    secretUses++;
    return 'test-gcs-access-token';
  };
  const openLocal = async (resolveSourceSecret?: () => Promise<string>) => {
    const client = await openGcsLocal(hostInput, resolveEffectSecret, resolveSourceSecret);
    closeHosts.push(() => client.close());
    return client;
  };
  const openHttps = async () => {
    const host = await openGcsHttps(hostInput, resolveEffectSecret);
    closeHosts.push(host.close);
    return {close: host.close, async client() {
      const reviewer = await host.client();
      closeHosts.push(() => reviewer.close());
      return reviewer;
    }};
  };
  const readNative = async (ref: Execution['ref'], submissionRef: ReturnType<Client['newSubmission']>) => {
    await Promise.all([
      writeFile(join(root, 'original-run.json'), canonicalJson(ref), {mode: 0o600, flag: 'wx'}),
      writeFile(join(root, 'original-submission.json'), canonicalJson(submissionRef), {mode: 0o600, flag: 'wx'}),
    ]);
    const read = promisify(execFile)(binary, [
      '--mode', 'local', '--config-root', source, '--config-file', 'config.json', '--input-root', root,
      'read', '--ref-file', 'original-run.json', '--submission-ref-file', 'original-submission.json',
      '--result-name', 'answer', '--purpose', 'inspection', '--format', 'jsonl',
      '--attempt-id', 'gcs-delete-native-cold-read', '--max-output-bytes', '65536',
    ], {cwd: root, timeout: 15_000,
      env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)}});
    assert.ok(read.child.pid);
    assert.notEqual(read.child.pid, process.pid);
    const {stdout} = await read;
    return stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  };
  return {directory, hostInput, mappingRef, openLocal, openHttps, readNative, secretUses: () => secretUses};
}

function deleteProgram(mapping: string, rows = [{name}]) {
  return {version: 'actql/0.1', id: 'gcs-public-delete', stages: [{id: 'objects', inputs: {},
    steps: [{values: {schema: {name: {type: 'string', nullable: false}}, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['name']}},
    effects: {remove: {delete: {target, mapping, from: {result: 'rows'}, id: 'name'}}}}],
  results: {answer: {from: {stage: 'objects', result: 'rows'}}}};
}

async function holdDelete(client: Client, mapping: string, rows?: {name: string}[]) {
  const document = JSON.stringify(deleteProgram(mapping, rows));
  const submissionRef = client.newSubmission({nonce: 'gcs-delete'});
  const execution = await client.startSource(document, {format: 'json', submissionRef});
  const held = await waitForDeleteCheckpoint(execution, AbortSignal.timeout(15_000));
  return {execution, held, submissionRef};
}

async function waitForDeleteCheckpoint(execution: Execution, deadline: AbortSignal) {
  let held = await execution.status();
  while (held.status !== 'waiting_checkpoint' && !terminalStates.includes(held.status)) {
    await sleep(50, undefined, {signal: deadline});
    held = await execution.status();
  }
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.ok(held.checkpoint);
  return held;
}

test('GCS DELETE fixture publishes the exact Source Catalog and single DELETE Mapping', async t => {
  const account = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'gcs-delete-public',
    entries: []});
  for (const withSource of [false, true]) {
    const {publication, catalogCid, publicationEvidenceCid, mappingRef, sourceEnvironment} =
      await publicationOriginal('/gcs-test/site.json', account, withSource);
    assert.match(catalogCid, /^sha256:[0-9a-f]{64}$/u);
    assert.match(publicationEvidenceCid, /^sha256:[0-9a-f]{64}$/u);
    const environment = JSON.parse(publication);
    assert.equal(environment.version, 'actql-check-environment/0.1');
    assert.equal(environment.connector_catalogs.length, 1);
    assert.equal(environment.mapping_contracts.length, 1);
    assert.equal(environment.mapping_contracts[0].mapping_ref, mappingRef);
    if (withSource) {
      assert(sourceEnvironment);
      const source = JSON.parse(sourceEnvironment.wire);
      assert.deepEqual(source.connector_catalogs, environment.connector_catalogs);
      assert.deepEqual(source.mapping_contracts.map((mapping: {mapping_ref: string}) => mapping.mapping_ref),
        ['mapping:exports.gcs.objects.upload.v1']);
    }
    t.diagnostic(`GCS publication ${publicationEvidenceCid} has ${Buffer.byteLength(publication)} bytes`);
  }
});

test('signed adopted GCS DELETE plans the same original Mapping from Local and HTTPS without provider I/O', async t => {
  const installed = await installation(t);
  const physical = await provider(t, false);
  const publication = JSON.parse(await readFile(join(installed.directory, 'source', 'gcs-publication.json'), 'utf8'));
  const [mapping] = publication.mapping_contracts;
  const program = deleteProgram(installed.mappingRef);

  async function verify(client: Awaited<ReturnType<typeof installed.openLocal>>) {
    const {items} = await client.checkpoints();
    assert.deepEqual(items, []);
    const plan = await client.plan(program, {kind: 'program'});
    assert.equal(plan.version, 'actql-effectful-static-plan-view/0.1');
    assert.equal(plan.computation.plan_view.provider_io, 0);
    assert.deepEqual(plan.effect_set.members.map(member => [member.effect_id, member.effect_kind, member.contract]), [
      ['remove', 'delete', {kind: 'mapping', reference: installed.mappingRef,
        contract_cid: mapping.mapping_contract_cid, declared_target: target}],
    ]);
    assert.deepEqual(physical.seen(), []);
    assert.equal(installed.secretUses(), 0);
  }

  const local = await installed.openLocal();
  await verify(local);
  await local.close();
  const host = await installed.openHttps();
  const remote = await host.client();
  await verify(remote);
  await remote.close();
  await host.close();
  const cold = await installed.openLocal();
  await verify(cold);
  await cold.close();
});

test('signed adopted GCS captures the Effect input and target from the same Source Site', async t => {
  const installed = await installation(t, {withSource: true});
  const exchange = await openHttpsExchangeFixture(t, {
    additionalDnsName: providerHostname,
    routes: [
      {method: 'GET', pathname: '/storage/v1/b/bucket/o', handle(request) {
        assert.equal(request.authorized, true);
        return {status: 200, body: JSON.stringify({kind: 'storage#objects', items: [JSON.parse(before)]})};
      }},
      {method: 'GET', pathname: path, handle(request) {
        assert.equal(request.authorized, true);
        return {status: 200, body: before,
          headers: {'content-encoding': 'identity', 'x-goog-generation': '9007199254740993', 'x-goog-metageneration': '2'}};
      }},
    ],
  });
  t.after(redirectProviderSocket({origin: exchange.origin, ca: exchange.ca}, t.mock));
  const client = await installed.openLocal(async () => 'test-gcs-access-token');
  const original = deleteProgram(installed.mappingRef);
  const [stage] = original.stages;
  const program = {...original, stages: [{...stage,
    inputs: {source: {connector: 'exports', resource, view: 'records', request: {prefix: null}}},
    steps: [{from: 'source', filter: 'true', as: 'listed'},
      {from: 'listed', select: ['name'], as: 'selected'}],
  }]};
  const signal = AbortSignal.timeout(15_000);
  const run = await client.startSource(JSON.stringify(program), {
    format: 'json', submissionRef: client.newSubmission({nonce: 'gcs-same-site-effect-source'}), signal,
  });
  const waiting = await waitForDeleteCheckpoint(run, signal);
  const attached = await client.attach(run.ref);
  assert.equal((await attached.status()).run_id, waiting.run_id);
  const {items} = await client.checkpoints({checkpointId: waiting.checkpoint!.checkpoint_id});
  assert.equal(items.length, 1);
  assert.equal(items[0].kind, 'effect_set');
  assert.deepEqual(exchange.seen().map(({method, path: targetPath}) => [method, targetPath?.split('?')[0]]),
    [['GET', '/storage/v1/b/bucket/o'], ['GET', path]]);
});

for (const lost of [false, true]) {
  test(`signed adopted GCS DELETE ${lost ? 'loses the physical reply without resending' : 'publishes the same Run and cold Result'}`, async t => {
    const installed = await installation(t);
    const physical = await provider(t, lost);
    const local = await installed.openLocal();
    assert.deepEqual(physical.seen(), []);
    assert.equal(installed.secretUses(), 0);
    const {execution, held, submissionRef} = await holdDelete(local, installed.mappingRef);
    assert.deepEqual(physical.seen().map(({method, path, authorized}) => [method, path, authorized]), [['GET', path, true]]);
    assert.equal(physical.applied(), false);
    await local.close();

    const host = await installed.openHttps();
    const reviewer = await host.client();
    const attached = await reviewer.attach(execution.ref);
    assert.equal((await attached.status()).run_id, held.run_id);
    await approveDelete(installed.hostInput, reviewer, execution.ref, held);
    const terminal = await attached.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assert.equal(terminal.status, lost ? 'needs_reconciliation' : 'succeeded', JSON.stringify(terminal));
    assert.equal(terminal.run_id, held.run_id);
    assert.equal(physical.applied(), true);
    assert.deepEqual(physical.seen().map(({method, path, body, authorized}) => [method, path, body, authorized]), [
      ['GET', path, '', true], ['GET', path, '', true], ['DELETE', conditionalPath, '', true],
    ]);
    await reviewer.close();
    await host.close();

    const cold = await installed.openLocal();
    const saved = await cold.attach(execution.ref);
    assert.deepEqual(saved.ref, execution.ref);
    assert.equal((await saved.status()).status, terminal.status);
    if (lost) {
      await assert.rejects(saved.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.equal((await saved.reconcile({signal: AbortSignal.timeout(15_000)})).status, 'needs_reconciliation');
    } else {
      assert.deepEqual(await saved.result('answer').all(), [{name}]);
    }
    await cold.close();
    if (!lost) assert.deepEqual(await installed.readNative(execution.ref, submissionRef), [{name}]);
    assert.equal(physical.seen().length, 3);
  });
}

for (const interruptedBy of ['local', 'https'] as const) {
  const recoveredBy = interruptedBy === 'local' ? 'https' : 'local';
  test(`signed adopted GCS DELETE recovers a saved raw response from ${interruptedBy} on ${recoveredBy} without resending`, async t => {
    const installed = await installation(t);
    const physical = await provider(t, false);
    const local = await installed.openLocal();
    const {execution, held} = await holdDelete(local, installed.mappingRef);
    assert.deepEqual(physical.seen().map(({method, path, authorized}) => [method, path, authorized]), [['GET', path, true]]);
    await local.close();

    const input = {host: installed.hostInput, provider: physical.socket, ref: execution.ref, held, rows: [{name}]};
    const leaseMark = join(installed.hostInput.operatorHome, 'delete-response.lease-expiry');
    const {pid: interruptedPid} = await deleteInNewProcess({...input, transport: interruptedBy, step: 'cut', leaseMark});
    assert.equal(physical.applied(), true);
    const traffic = physical.seen().map(({method, path, body, authorized}) => [method, path, body, authorized]);
    assert.deepEqual(traffic, [['GET', path, '', true], ['GET', path, '', true], ['DELETE', conditionalPath, '', true]]);

    const expiry = Number(await readFile(leaseMark, 'utf8'));
    assert.ok(Number.isSafeInteger(expiry) && expiry > 0);
    const now = expiry + 1;
    const {pid: recoveredPid} = await deleteInNewProcess({...input, transport: recoveredBy, step: 'recover', now});
    assert.equal(physical.seen().length, traffic.length);
    const {pid: coldPid} = await deleteInNewProcess({...input, transport: interruptedBy, step: 'cold', now});
    assert.equal(physical.seen().length, traffic.length);
    assert.equal(new Set([interruptedPid, recoveredPid, coldPid]).size, 3);
  });
}


test('adopted GCS DELETE retains its first receipt when the next object is replaced', async t => {
  const installed = await installation(t);
  const physical = await provider(t, false, true);
  const local = await installed.openLocal();
  const rows = [{name}, {name: nextName}];
  const {execution, held} = await holdDelete(local, installed.mappingRef, rows);
  assert.deepEqual(physical.seen().map(({method, path}) => [method, path]), [['GET', path], ['GET', nextPath]]);
  await local.close();

  const leaseMark = join(installed.hostInput.operatorHome, 'first-delete-receipt.lease-expiry');
  const input = {host: installed.hostInput, provider: physical.socket, ref: execution.ref, held, rows};
  const stopped = await deleteInNewProcess({...input, transport: 'local', step: 'cut', afterReceipt: true, leaseMark});
  const receipts = () => readCommittedEffectReceipts(installed.directory, execution.ref.runDefinitionCid);
  const prior = receipts();
  assert.equal(prior.length, 1);
  assert.equal(physical.applied(), true);
  assert.deepEqual(physical.seen().filter(call => call.method === 'DELETE').map(call => call.path), [conditionalPath]);
  const beforeRecovery = physical.seen().length;
  physical.replaceNext();

  const expiry = Number(await readFile(leaseMark, 'utf8'));
  assert.ok(Number.isSafeInteger(expiry) && expiry > 0);
  const now = expiry + 1;
  const recovered = await deleteInNewProcess({...input, transport: 'https', step: 'recover', now, expected: 'failed'});
  assert.deepEqual(physical.seen().filter(call => call.method === 'DELETE').map(call => call.path), [conditionalPath]);
  assert.deepEqual(physical.seen().slice(beforeRecovery).map(({method, path}) => [method, path]),
    [['GET', nextPath]]);
  assert.deepEqual(receipts(), prior);
  const calls = physical.seen().length;
  const cold = await deleteInNewProcess({...input, transport: 'local', step: 'cold', now, expected: 'failed'});
  assert.equal(new Set([stopped.pid, recovered.pid, cold.pid]).size, 3);
  assert.deepEqual(cold.state, recovered.state);
  assert.equal(physical.seen().length, calls);
  assert.deepEqual(receipts(), prior);
});
