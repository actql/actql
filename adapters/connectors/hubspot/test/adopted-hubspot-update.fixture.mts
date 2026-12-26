import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import test from 'node:test';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest}
  from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture}
  from '../../../../scripts/test-native-local-source-result.mjs';

const invoke = promisify(execFile);
const consumer = process.env.ACTQL_TEST_HUBSPOT_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const resolve = createRequire(join(consumer, 'package.json')).resolve;
const connectUrl = pathToFileURL(resolve('@actql/local-node')).href;
const localPackage = new URL('.', connectUrl);
const runtime = dirname(dirname(binary));
const {connect}: typeof import('@actql/local-node') = await import(connectUrl);

const connectorId = 'hubspot';
const resource = 'companies';
const providerConnection = 'hubspot:' + connectorId;
const token = 'fixture-hubspot-update-token';
const id = '9007199254740993';
const properties = {results: ['name', 'marker'].map(name => ({
  name, type: 'string', fieldType: 'text', calculated: false,
  modificationMetadata: {readOnlyValue: false},
}))};
const identity = {portalId: 7, accountType: 'STANDARD'};
const rows = [{id, name: 'after'}];
const writePath = '/crm/v3/objects/companies/batch/update';
const body64 = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64');

async function originalMapping() {
  const common = await import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    localPackage).href);
  const provider = await import(new URL('_build/js/release/build/connectors/hubspot/host_node/host_node.js',
    localPackage).href);
  const catalog = checked(provider.hubspotProjectProperties(Buffer.from(JSON.stringify(properties)),
    resource, 4096, 1000, 20, 10, 256));
  const schema = checked(provider.hubspotObjectSchemaWire(catalog, ['marker', 'name'],
    4, 256, 4096, 1000, 20)) as string;
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'hubspot', 'hubspot/0.1', JSON.stringify({views: [{resource, resource_kind: 'object',
      schema_wire: schema, schema_cid: 'sha256:' + createHash('sha256').update(schema).digest('hex'),
      facts_wire: provider.hubspotObjectRelationFactsWire()}]}), undefined));
  const {manifest_entry_cid: manifest} = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration));
  const mapping = checked(provider.hubspotPrepareExecutionMapping(catalog, connectorId, manifest,
    resource, 1, 'id', ['name'], [], 10, 100, 256, 100000, 10000, 64));
  return provider.hubspotExecutionMappingRef(mapping) as string;
}

function program(mapping: string) {
  const type = {type: 'string', nullable: false};
  return JSON.stringify({version: 'actql/0.1', id: 'hubspot-update',
    stages: [{id: 'source', inputs: {}, steps: [{values: {schema: {id: type, name: type}, rows}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id', 'name']}},
      effects: {save: {update: {target: 'connector://hubspot/companies', mapping,
        from: {result: 'rows'}, id: 'id', set: {name: {field: 'name'}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

test('an adopted HubSpot UPDATE waits for CLI approval and a separate SDK process reads its saved Result', async t => {
  const [nativeArtifact, sdkArtifact, mapping] = await Promise.all([
    readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
    readFile(new URL('_build/local-runtime/artifact.json', localPackage), 'utf8').then(JSON.parse),
    originalMapping(),
  ]);
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-hubspot-update-',
    label: 'Adopted HubSpot UPDATE'});
  t.after(() => { scratch.close(); });
  const directory = join(scratch.path, 'host');
  const operatorHome = join(scratch.path, 'operator');
  const operatorConfig = join(operatorHome, '.config', 'actql');
  await mkdir(operatorConfig, {recursive: true, mode: 0o700});
  await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  const formerHome = process.env.HOME;
  const formerToken = process.env.ACTQL_TEST_HUBSPOT_TOKEN;
  process.env.HOME = operatorHome;
  process.env.ACTQL_TEST_HUBSPOT_TOKEN = token;
  t.after(() => {
    if (formerHome === undefined) delete process.env.HOME;
    else process.env.HOME = formerHome;
    if (formerToken === undefined) delete process.env.ACTQL_TEST_HUBSPOT_TOKEN;
    else process.env.ACTQL_TEST_HUBSPOT_TOKEN = formerToken;
  });

  const applied: string[] = [];
  const api = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: 'Bearer ' + token},
    routes: [
      {method: 'GET', pathname: '/account-info/v3/details', handle: () => ({body: identity})},
      {method: 'GET', pathname: '/crm/v3/properties/companies', handle: () => ({body: properties})},
      {method: 'POST', pathname: '/crm/v3/objects/companies/batch/read', handle(request) {
        assert.deepEqual(JSON.parse(request.body).inputs, [{id}]);
        return {body: {status: 'COMPLETE', results: [{id, archived: false,
          updatedAt: '2025-01-02T03:04:05.000Z', properties: {name: 'before'}}]}};
      }},
      {method: 'POST', pathname: writePath, handle(request) {
        const {inputs} = JSON.parse(request.body);
        assert.equal(inputs.length, 1);
        assert.equal(inputs[0].id, id);
        assert.equal(inputs[0].properties.name, 'after');
        assert.match(inputs[0].properties.marker, /^sha256:[a-f0-9]{64}$/u);
        applied.push(inputs[0].properties.marker);
        return {body: {status: 'COMPLETE', results: [{id, archived: false, properties: {name: 'after'}}]}};
      }},
    ],
  });
  const configuration = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact: nativeArtifact, directory, resultName: 'answer'});
  const configPath = join(configuration, 'config.json');
  const accountPath = join(configuration, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  const issuer = 'hubspot-update-fixture-key';
  const attestation = 'key/initial-host-attestation';
  const delegated = {...residentSourceFixturePermission('hubspot-effect', resource, 'effect'),
    connection: {any_of: [providerConnection]}, outcome: 'delegate'};
  const providerReads = ['account', 'properties', resource].map(item => ({
    ...residentSourceFixturePermission('hubspot-read-' + item, item, 'read'),
    connection: {any_of: [providerConnection]},
  }));
  account.entries = [...account.entries, delegated, ...providerReads,
    residentSourceFixturePermission('hubspot-issuer', 'credential/' + issuer, 'issue'),
    residentSourceFixturePermission('hubspot-approve', 'run', 'resolve'),
    residentSourceFixturePermission('hubspot-host-sign', attestation, 'sign')]
    .sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  const accountWire = canonicalJson(account);
  const file = (name: string) => join(configuration, name + '.json');
  const site = {version: 'actql-installed-hubspot-site/0.1', apiOrigin: api.origin,
    journalRoot: join(scratch.path, 'credential-journal'), namespaceId: 'namespace-a',
    siteKey: 'hubspot-test-site', siteGeneration: 1, environment: 'test',
    credentialAuthorityId: issuer, credentialKeyId: 'hubspot-key',
    credentialPrivateKeyPath: join(scratch.path, 'credential.key'),
    tokenEnvironment: 'ACTQL_TEST_HUBSPOT_TOKEN', caPath: api.caPath};
  const documents = {
    source: {version: 'actql-installed-hubspot-source/0.1', connectorId, portalId: '7',
      resources: [{resource, objectType: resource}], metadataPath: file('metadata'), siteProfilePath: file('site'),
      accountConfigurationWire: accountWire, queryAliases: [],
      metadataResources: {'hubspot:account:details': 'account', 'hubspot:properties:read': 'properties'},
      limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 81920, maxNodes: 1000, maxDepth: 20,
        maxProperties: 10, maxNameUnits: 256, maxPages: 2, maxRows: 2, maxRequests: 20, perPage: 1,
        maxColumns: 4, maxCursorBytes: 192, maxIdentityBytes: 4096, maxTargetBytes: 4096,
        maxRouteComponentBytes: 256, maxValueNodes: 100, maxValueTextBytes: 4096, maxRowsWireBytes: 4096,
        maxRowsWireNodes: 1000, maxRowsWireDepth: 20, maxObjects: 2, maxDeclarationBytes: 4096,
        maxDeclarationNodes: 1000, maxSecretBytes: 128}},
    site,
    metadata: {version: 'actql-hubspot-read-metadata/0.1', connectorId, portalId: '7', apiOrigin: api.origin,
      accountBody: body64(identity), objects: [{resource, objectType: resource, propertiesBody: body64(properties)}]},
    effect: {version: 'actql-installed-hubspot-effect/0.1', connectorId, sourceProfilePath: file('source'),
      writes: [{resource, fields: ['name'], markerProperty: 'marker'}]},
    issuer: {version: 'actql-config/0.1', native: {credential_issuer: {
      enabled: true, issuer_authority: issuer, principal: 'operator', connection: 'cli',
      max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z',
    }}},
  };
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  config.native.local.effect_http_installation = {profile_file: basename(file('effect')), site_file: basename(file('site')),
    publication_file: basename(file('metadata')), issuer_file: basename(file('issuer'))};
  config.native.local.initial_host_signing = {principal: 'operator', connection: 'cli', resource: attestation};
  config.native.local.installation_files = [...config.native.local.installation_files,
    'host.json', ...Object.keys(documents).map(name => basename(file(name)))].sort();
  await Promise.all([
    writeFile(accountPath, accountWire, {mode: 0o600}),
    writeFile(configPath, canonicalJson(config), {mode: 0o600}),
    writeFile(site.credentialPrivateKeyPath, generateKeyPairSync('ed25519').privateKey.export({
      format: 'pem', type: 'pkcs8'}), {mode: 0o600}),
    ...Object.entries(documents).map(([key, value]) => writeFile(file(key), canonicalJson(value), {mode: 0o600})),
  ]);
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: configuration, initializeSigning: true});
  const openClient = () => connect({mode: 'local', durability: 'durable', installation: {directory}});
  const client = await openClient();
  const {ref, held} = await (async () => {
    try {
      const submission = client.newSubmission({nonce: 'hubspot-update'});
      const run = await client.startSource(program(mapping), {format: 'json', submissionRef: submission});
      return {ref: run.ref, held: await run.wait({until: 'checkpoint', signal: AbortSignal.timeout(15000)})};
    } finally { await client.close(); }
  })();
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.equal(held.checkpoint?.kind, 'effect_set');
  assert.deepEqual(applied, []);
  assert.equal(api.seen().filter(request => request.pathname === writePath).length, 0);

  const env = {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime),
    ACTQL_TEST_HUBSPOT_TOKEN: token};
  const approval = await invoke(binary, ['--mode', 'local', '--config-root', configuration,
    '--config-file', 'config.json', 'approve', held.checkpoint!.checkpoint_id, '--wait', '--json'],
    {cwd: directory, env, timeout: 20000});
  const completed = JSON.parse(approval.stdout);
  assert.equal(completed.run_id, held.run_id);
  assert.equal(completed.status, 'succeeded', approval.stdout);
  assert.equal(applied.length, 1);
  assert.equal(api.seen().filter(request => request.pathname === writePath).length, 1);

  const before = api.seen().length;
  const reader = await openClient();
  const expected = await (async () => {
    try {
      const run = await reader.attach(ref);
      assert.equal((await run.status()).run_id, held.run_id);
      return await run.result('answer').describe();
    } finally { await reader.close(); }
  })();
  const coldEnv = {...env, ACTQL_TEST_HUBSPOT_TOKEN: undefined};
  const cold = await invoke(process.execPath, ['--input-type=module', '-e', `
    const [url, directory, wire] = process.argv.slice(1);
    const {connect} = await import(url);
    const client = await connect({mode: 'local', durability: 'durable', installation: {directory}});
    try {
      const run = await client.attach(JSON.parse(wire));
      const status = await run.status();
      const result = run.result('answer');
      console.log(JSON.stringify({pid: process.pid, status, result: await result.describe(), rows: await result.all()}));
    } finally { await client.close(); }
  `, connectUrl, directory, JSON.stringify(ref)], {cwd: directory, env: coldEnv, timeout: 20000});
  const saved = JSON.parse(cold.stdout);
  assert.notEqual(saved.pid, process.pid);
  assert.equal(saved.status.run_id, held.run_id);
  assert.equal(saved.status.status, 'succeeded');
  assert.equal(saved.result.resultArtifactCid, expected.resultArtifactCid);
  assert.deepEqual(saved.rows, rows);
  assert.equal(api.seen().length, before);
  scratch.passed();
});
