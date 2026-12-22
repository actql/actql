import assert from 'node:assert/strict';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign} from 'node:crypto';
import {mkdir, readFile, realpath, rm, mkdtemp, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import tls, {getCACertificates, setDefaultCACertificates, type ConnectionOptions} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as gcs from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {checked} from '../../../host-common/runtime-result.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source-environment.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {checkInstalledGcsEffectProfile} from '../host/installed-gcs-effect.mjs';
import {restoreGcsSourceDeclaration} from '../host/gcs-source-declaration.mjs';
import {prepareGcsObjectBinding} from '../site/gcs-owned-object-request.mjs';

const principal = 'operator', clientConnection = 'cli', connection = 'gcs:project/bucket';
const authority = 'gcs-effect-fixture-issuer', token = 'gcs-reviewer-token', alias = 'GCS_EFFECT_FIXTURE_TOKEN';
const resource = 'objects', target = 'connector://exports/objects', name = 'in/e\u0301%2F.csv';
const path = '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv';
const conditionalPath = path + '?generation=9007199254740993&ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2';
const before = '{"bucket":"bucket","name":"in/é%2F.csv","generation":"9007199254740993","metageneration":"2","size":"7"}';
const cid = (value: string) => 'sha256:' + createHash('sha256').update(value).digest('hex');

async function publicationOriginal(siteProfilePath: string, accountConfigurationWire: string) {
  const {declaration, declared} = restoreGcsSourceDeclaration(common, {
    version: 'actql-installed-gcs-source/0.1', connectorId: 'exports', project: 'project', bucket: 'bucket',
    prefix: 'in/', mediaType: 'text/csv', siteProfilePath, accountConfigurationWire,
    limits: {maxListingItems: 3, maxExaminedItems: 9, maxPages: 4, maxAttempts: 4, maxListingBytes: 32768,
      maxDurationMs: 10000, maxPathBytes: 1024, maxPageBytes: 8192, maxPageItems: 9,
      maxRequestBytes: 4096, maxContentBytes: 4096},
  }, undefined, {includeObjects: true});
  const declarationWire = common.clientProgramRowSourceDeclarationJson(declaration);
  const catalogCid = declared.catalog_cid;
  const binding = prepareGcsObjectBinding(gcs, {kind: 'delete', bucket: 'bucket', prefix: 'in/', catalogCid,
    installationCid: cid('GCS publication construction'), contractCid: cid('GCS Mapping construction'),
    permissions: ['storage.objects.delete', 'storage.objects.get'],
    metadata: {maxBytes: 8192, maxNodes: 1000, maxDepth: 12, maxEntries: 16},
    maxPathBytes: 4096, maxBodyBytes: 8192, maxIdentityBytes: 16384});
  const mappingWire = checked(gcs.gcsObjectMutationMappingJson(binding, declarationWire,
    'exports', 65536, 8192, 64));
  assert(typeof mappingWire === 'string');
  const mapping = JSON.parse(mappingWire);
  assert.equal(mapping.target_ref, target);
  assert.equal(mapping.permission_rules[0].effect_kind, 'delete');
  const {wire: publication, evidenceCid: publicationEvidenceCid} = rowSourceCheckEnvironment(
    await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
    JSON.parse(declarationWire), [mappingWire]);
  assert(Buffer.byteLength(publication) <= 65536);
  return {publication, catalogCid, publicationEvidenceCid, mappingRef: mapping.mapping_ref};
}

async function provider(t: TestContext, lost: boolean) {
  const hostname = 'storage.googleapis.com';
  let applied = false;
  const exchange = await openHttpsExchangeFixture(t, {
    additionalDnsName: hostname,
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
    ],
    faults: lost ? [{method: 'DELETE', pathname: path, kind: 'apply-then-lose-reply'}] : [],
  });
  const connect = tls.connect;
  const endpoint = new URL(exchange.origin);
  // Undici owns the Effect exchange. Route its socket to the fixture while
  // preserving the admitted origin and verifying the original GCS TLS name.
  const redirect = t.mock.method(tls, 'connect', (...args: unknown[]) => {
    const [options, ...rest] = args;
    assert(options !== null && typeof options === 'object');
    const selected = options as ConnectionOptions;
    if (selected.host === '127.0.0.1' || selected.host === 'localhost') {
      return Reflect.apply(connect, tls, args);
    }
    assert.equal(selected.host, hostname);
    assert.equal(selected.servername, hostname);
    assert.equal(Number(selected.port), 443);
    assert.notEqual(selected.rejectUnauthorized, false);
    assert.equal(selected.socket, undefined);
    return Reflect.apply(connect, tls, [{...selected, host: endpoint.hostname,
      port: Number(endpoint.port), ca: exchange.ca}, ...rest]);
  });
  syncBuiltinESMExports();
  t.after(() => { redirect.mock.restore(); syncBuiltinESMExports(); });
  return {seen: exchange.seen, applied: () => applied};
}

async function installation(t: TestContext) {
  const [{adoptNativeLocalForTest}, {residentSourceFixturePermission, writeFiniteValuesOperatorFixture}] = await Promise.all([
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
  const {publication, mappingRef, publicationEvidenceCid, catalogCid} =
    await publicationOriginal(siteProfilePath, accountConfigurationWire);
  const profile = checkInstalledGcsEffectProfile({version: 'actql-installed-gcs-effect/0.1',
    connectorId: 'exports', project: 'project', bucket: 'bucket', prefix: 'in/',
    siteProfilePath, publicationPath, accountConfigurationWire, publicationEvidenceCid, catalogCid});
  await Promise.all([
    writeFile(join(source, profileFile), canonicalJson(profile), {mode: 0o600}),
    writeFile(publicationPath, publication, {mode: 0o600}),
    writeFile(siteProfilePath, canonicalJson({
      version: 'actql-installed-gcs-site/0.1', siteKey: 'gcs-delete-fixture', siteGeneration: 1,
      credentialAuthorityId: authority, credentialKeyId: 'gcs-fixture-key', credentialPrivateKeyPath: providerKey,
      environment: 'test', namespaceId: 'gcs-delete', journalRoot: join(root, 'credential-journal'),
      tokenEnvironment: alias,
    }), {mode: 0o600}),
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
  local.installation_files = [...local.installation_files, profileFile, siteFile, publicationFile, issuerFile, 'host.json'].sort();
  assert(local.installation_files.length <= 11, JSON.stringify(local.installation_files));
  await writeFile(configPath, canonicalJson(configuration));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const [{connect}, {openAdoptedSalesforceHttps: openAdoptedHttps}] = await Promise.all([
    import('@actql/node'), import('../../salesforce/test/adopted-salesforce-source.fixture.mjs'),
  ]);
  const {ca, cert, key} = await fixtureCertificates(root);
  setDefaultCACertificates([...priorCa, ca.toString('utf8')]);
  let secretUses = 0;
  const resolveEffectSecret = async () => {
    secretUses++;
    return 'test-gcs-access-token';
  };
  const openLocal = async () => {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveEffectSecret}});
    closeHosts.push(() => client.close());
    return client;
  };
  const openHttps = async () => {
    const host = await openAdoptedHttps({directory, resolveEffectSecret,
      authenticate: header => header === `Bearer ${token}` ? principal : undefined,
      authorization: {principal, connection: clientConnection, realization: 'source-free-values',
        currentAccount: name => name === principal ? Buffer.from(accountConfigurationWire) : undefined}}, {cert, key});
    closeHosts.push(host.close);
    return {close: host.close, async client() {
      const reviewer = await host.client(token);
      closeHosts.push(() => reviewer.close());
      return reviewer;
    }};
  };
  return {directory, mappingRef, openLocal, openHttps, secretUses: () => secretUses};
}

function deleteProgram(mapping: string) {
  return {version: 'actql/0.1', id: 'gcs-public-delete', stages: [{id: 'objects', inputs: {},
    steps: [{values: {schema: {name: {type: 'string', nullable: false}}, rows: [{name}]}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['name']}},
    effects: {remove: {delete: {target, mapping, from: {result: 'rows'}, id: 'name'}}}}],
  results: {answer: {from: {stage: 'objects', result: 'rows'}}}};
}

test('GCS DELETE fixture publishes the exact Source Catalog and single DELETE Mapping', async t => {
  const {publication, catalogCid, publicationEvidenceCid, mappingRef} = await publicationOriginal(
    '/gcs-test/site.json', canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'gcs-delete-public',
      entries: []}));
  assert.match(catalogCid, /^sha256:[0-9a-f]{64}$/u);
  assert.match(publicationEvidenceCid, /^sha256:[0-9a-f]{64}$/u);
  const environment = JSON.parse(publication);
  assert.equal(environment.version, 'actql-check-environment/0.1');
  assert.equal(environment.connector_catalogs.length, 1);
  assert.equal(environment.mapping_contracts.length, 1);
  assert.equal(environment.mapping_contracts[0].mapping_ref, mappingRef);
  t.diagnostic(`GCS publication ${publicationEvidenceCid} has ${Buffer.byteLength(publication)} bytes`);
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

for (const lost of [false, true]) {
  test(`signed adopted GCS DELETE ${lost ? 'loses the physical reply without resending' : 'publishes the same Run and cold Result'}`, async t => {
    const installed = await installation(t);
    const physical = await provider(t, lost);
    const local = await installed.openLocal();
    assert.deepEqual(physical.seen(), []);
    assert.equal(installed.secretUses(), 0);
    const document = JSON.stringify(deleteProgram(installed.mappingRef));
    const execution = await local.startSource(document, {format: 'json', submissionRef: local.newSubmission({nonce: 'gcs-delete'})});
    const deadline = AbortSignal.timeout(15_000);
    let held = await execution.status();
    while (held.status !== 'waiting_checkpoint' &&
        !['succeeded', 'failed', 'needs_reconciliation', 'cancelled'].includes(held.status)) {
      await sleep(50, undefined, {signal: deadline});
      held = await execution.status();
    }
    assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
    assert.ok(held.checkpoint);
    assert.deepEqual(physical.seen().map(({method, path, authorized}) => [method, path, authorized]), [['GET', path, true]]);
    assert.equal(physical.applied(), false);
    await local.close();

    const host = await installed.openHttps();
    const reviewer = await host.client();
    const attached = await reviewer.attach(execution.ref);
    assert.equal((await attached.status()).run_id, held.run_id);
    const {items} = await reviewer.checkpoints({checkpointId: held.checkpoint.checkpoint_id});
    assert.equal(items.length, 1);
    const [checkpoint] = items;
    assert.equal(checkpoint.kind, 'effect_set');
    assert.equal(checkpoint.checkpointCid, held.checkpoint.checkpoint_cid);
    const signingKey = createPrivateKey(await readFile(join(installed.directory, 'state', 'local-signing-key.pem')));
    const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
    const keyId = cid(canonicalJson({version: 'actql-local-signing-public-key/0.1',
      algorithm: 'ed25519', public_key: publicKey.toString('base64')}));
    const approval = await reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer: {
      keyId, reviewerId: principal, authorityScopeCid: execution.ref.authorityScopeCid,
      sign: bytes => sign(null, bytes, signingKey),
    }});
    assert.deepEqual(approval.results.map(item => item.status), ['committed']);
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
    assert.equal(physical.seen().length, 3);
    await cold.close();
  });
}
