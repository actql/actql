import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState} from '@actql/sdk';
import {hubSpotCheckEnvironment, hubSpotSchemaWire as schema} from './hubspot-check-environment.fixture.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {testAdoptedHttpSourceContract, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';

const consumer = process.env.ACTQL_TEST_HUBSPOT_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const runtime = dirname(dirname(binary));
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
const invoke = promisify(execFile);

const connection = 'hubspot:hubspot';
const identity = {portalId: 7, accountType: 'STANDARD'};
const properties = {results: [
  {name: 'amount', type: 'number', fieldType: 'number'},
  {name: 'tags', type: 'enumeration', fieldType: 'checkbox', options: [{value: 'a'}, {value: 'b'}]},
]};
const columns = [
  {name: 'id', contract: {type: 'string', nullable: false}},
  {name: 'amount', contract: {type: 'decimal', nullable: true, precision: 38, scale: 10}},
  {name: 'tags', contract: {type: 'array', nullable: true, items: {type: 'string', nullable: false}}},
];
const after = 'opaque /+é';
const ids = ['9007199254740993', '9007199254740994'];
const rows = ids.map(id => ({id, amount: '9007199254740993.0100000000', tags: ['a', 'b']}));
const target = '/crm/v3/objects/companies?archived=false&properties=amount%2Ctags&limit=1';
const paths = [
  '/account-info/v3/details', '/crm/v3/properties/companies', target,
  target + '&after=opaque%20%2F%2B%C3%A9', '/crm/v3/properties/companies',
];
const sql = 'SELECT id, amount, tags FROM hubspot.companies |> RESULT records';
const wire = (body: unknown) => Buffer.from(JSON.stringify(body)).toString('base64');

function program(id: string) {
  return {version: 'actql/0.1', id, stages: [{id: 'read',
    inputs: {companies: {connector: 'hubspot', resource: 'companies'}},
    steps: [{select: ['id', 'amount', 'tags'], as: 'selected'}],
    results: {records: {from: 'selected', fields: ['id', 'amount', 'tags']}},
  }], results: {records: {from: {stage: 'read', result: 'records'}}}};
}


type ReadCase = 'allowed' | 'missing-account' | 'changed-properties' |
  'duplicate-key' | 'cursor-at-limit' | 'overfull-page' | 'lost-page' | 'wide' |
  'retry-account' | 'retry-account-at-limit';

async function adopt(t: TestContext, outcome: ReadCase, probe?: AdoptedHttpSourceProbe) {
  const wide = outcome === 'wide';
  const extraNames = wide ? Array.from({length: 99}, (_, index) => 'text_' + String(index).padStart(2, '0')) : [];
  const selected = ['amount', 'tags', ...extraNames];
  const activeProperties = {results: [...properties.results, ...extraNames.map(name =>
    ({name, type: 'string', fieldType: 'text'}))]};
  const schemaWire = wide ? canonicalJson({...JSON.parse(schema), ...Object.fromEntries(extraNames.map(name =>
    [name, {type: 'string', nullable: true}]))}) : schema;
  const extras = Object.fromEntries(extraNames.map(name => [name, null]));
  const providerRow = (id: string) => ({id, archived: false,
    properties: {amount: '9007199254740993.01', tags: 'a;b', ...extras}});
  const [nativeArtifact, sdkArtifact, environment] = await Promise.all([
    readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
    readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
    hubSpotCheckEnvironment(local, schemaWire),
  ]);
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-hubspot-adopted-', label: 'Adopted HubSpot read'});
  let propertiesReads = 0;
  const provider = await openHttpsExchangeFixture(t, {
    credential: probe?.credential(),
    faults: outcome === 'lost-page'
      ? [{kind: 'lose-reply', method: 'GET', pathname: '/crm/v3/objects/companies'}]
      : outcome === 'retry-account' || outcome === 'retry-account-at-limit'
        ? [{kind: 'reply', method: 'GET', pathname: '/account-info/v3/details',
        reply: {status: 429, headers: {'retry-after': '0'}, body: identity}}] : [],
    routes: [
    {method: 'GET', pathname: '/account-info/v3/details', handle(request) {
      assert(request.authorized);
      return {body: identity};
    }},
    {method: 'GET', pathname: '/crm/v3/properties/companies', handle(request) {
      assert(request.authorized);
      const changed = propertiesReads++ % 2 === 1 && outcome === 'changed-properties';
      return {body: changed ? {results: [{...properties.results[0], hasUniqueValue: true}, properties.results[1]]}
        : activeProperties};
    }},
    {method: 'GET', pathname: '/crm/v3/objects/companies', handle(request) {
      assert(request.authorized);
      assert.equal(request.query.limit, '1');
      assert.deepEqual(request.query.properties?.split(',').sort(), [...selected].sort());
      const last = request.query.after !== undefined;
      if (last) assert.equal(request.query.after, after);
      const results = outcome === 'overfull-page' ? ids.map(providerRow) :
        [providerRow(ids[last && outcome !== 'duplicate-key' ? 1 : 0])];
      const cursor = !last || outcome === 'cursor-at-limit';
      const reply = {body: {results, ...(cursor
        ? {paging: {next: {after: last ? 'past-row-limit' : after, link: 'https://foreign.invalid/must-not-follow'}}}
        : {})}};
      return probe ? probe.page('results', () => reply) : reply;
    }},
  ]});
  const directory = join(scratch.path, 'host');
  const configuration = join(directory, 'source');
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  await Promise.all([
    writeFile(credentialPrivateKeyPath, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'}),
    writeFile(credentialSecretPath, 'hubspot-fixture-secret', {mode: 0o600, flag: 'wx'}),
  ]);

  const metadataFile = 'hubspot-original.json';
  const siteFile = 'hubspot-site.json';
  const resources = outcome === 'missing-account' ? ['companies', 'properties'] : ['account', 'companies', 'properties'];
  const accountConfigurationWire = JSON.stringify({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
    entries: resources.map(resource => ({
      ...residentSourceFixturePermission(resource + '-read', resource, 'read'),
      principal: {any_of: ['operator']}, connection: {any_of: [connection]},
    }))});
  const snapshots = JSON.parse(environment).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[];
  const snapshot = snapshots.find(value => value.source_ref === 'connector://hubspot/companies#records');
  assert(snapshot);
  const maxRequests = outcome === 'cursor-at-limit' || outcome === 'retry-account' ? 6 : 5;
  const maxResponseBytes = wide ? 8192 : 4096;
  const profile = {
    version: 'actql-installed-hubspot-source/0.1', connectorId: 'hubspot', portalId: '7',
    metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
    metadataResources: {'hubspot:account:details': 'account', 'hubspot:properties:read': 'properties'}, accountConfigurationWire,
    resources: [{resource: 'companies', objectType: 'companies'}],
    queryAliases: [{name: 'hubspot.companies', sourceRef: snapshot.source_ref,
      sourceViewContractCid: snapshot.source_view_contract_cid, schemaContractCid: snapshot.carrier_schema_contract_cid}],
    limits: {maxResponseBytes, maxTotalResponseBytes: maxResponseBytes * maxRequests, maxNodes: 1000, maxDepth: 20, maxProperties: wide ? 128 : 10,
      maxNameUnits: wide ? 2048 : 100, maxPages: outcome === 'cursor-at-limit' ? 3 : 2,
      maxRows: 2, maxRequests: probe?.maxRequests ?? maxRequests, perPage: 1,
      maxColumns: wide ? 128 : 3, maxCursorBytes: 192, maxIdentityBytes: 4096, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxValueNodes: wide ? 1000 : 100, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: wide ? 1000 : 100, maxRowsWireDepth: 10,
      maxObjects: 2, maxDeclarationBytes: wide ? 32768 : 4096, maxDeclarationNodes: wide ? 2000 : 1000, maxSecretBytes: 128},
  };
  const account = await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment, profile, siteFile,
    realization: 'row-source-acquired', sourceConnection: connection, resources, results: ['records'],
    site: {version: 'actql-installed-hubspot-site/0.1', apiOrigin: provider.origin,
      credentialAuthorityId: 'hubspot-fixture-authority', credentialKeyId: 'key',
      credentialPrivateKeyPath, ...(probe?.siteCredential(credentialSecretPath) ?? {credentialSecretPath}),
      caPath: provider.caPath, environment: 'test',
      journalRoot: join(scratch.path, 'credential-journal'), namespaceId: 'hubspot-fixture',
      siteGeneration: 1, siteKey: 'hubspot-read'},
    sourceInOperatorConfig: true,
    async prepareOperator(source) {
      const configPath = join(source, 'config.json');
      const config = JSON.parse(await readFile(configPath, 'utf8'));
      config.native.local.installation_files.push(metadataFile);
      config.native.local.installation_files.sort();
      await Promise.all([writeFile(configPath, canonicalJson(config)), writeFile(join(source, metadataFile), JSON.stringify({
        version: 'actql-hubspot-read-metadata/0.1', connectorId: 'hubspot', portalId: '7', apiOrigin: provider.origin,
        accountBody: wire(identity),
        objects: [{resource: 'companies', objectType: 'companies', propertiesBody: wire(activeProperties)}],
      }), {flag: 'wx'})]);
    }});
  const observed = () => provider.seen().map(({method, path, authorized}) => ({method, path, authorized}));
  assert.deepEqual(observed(), []);
  return {scratch, account, directory, configuration, observed, extraNames, extras, provider};
}

async function openSdk(
  t: TestContext,
  fixture: Awaited<ReturnType<typeof adopt>>,
  transport: 'Local' | 'HTTPS',
) {
  const {directory, account, scratch} = fixture;
  if (transport === 'Local') {
    return connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
  }
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  const tls = await fixtureCertificates(scratch.path);
  const token = 'hubspot-consumer-fixture';
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate: header => header === 'Bearer ' + token ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
      currentAccount: principal => principal === 'operator' ? account : undefined}});
  const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
  const previous = getCACertificates('default');
  let stopped = false;
  const stop = async () => {
    if (stopped) return;
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
      stopped = true;
    } finally {
      setDefaultCACertificates(previous);
    }
  };
  t.after(stop);
  setDefaultCACertificates([...previous, tls.ca.toString('utf8')]);
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  const client = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
  return {
    check: client.check.bind(client), attach: client.attach.bind(client),
    newSubmission: client.newSubmission.bind(client), startSource: client.startSource.bind(client),
    async close() {
      try {await client.close();} finally {await stop();}
    },
  };
}

function assertSucceeded(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error, undefined);
}

const expectedRequests = paths.map(path => ({method: 'GET', path, authorized: true}));

testAdoptedHttpSourceContract({
  connector: 'HubSpot', connect, program: sql, format: 'sql', result: 'records',
  secret: 'hubspot-fixture-secret', paths, firstPage: 2, secondPage: 3,
  assertRows: actual => assert.deepEqual(actual, rows),
  adopt: (t, probe) => adopt(t, 'allowed', probe),
});

for (const enoughRequests of [true, false]) {
  test(`Adopted HubSpot ${enoughRequests ? 'retries a rate-limited account lookup' : 'stops at the request limit after retrying'}`, async t => {
    const fixture = await adopt(t, enoughRequests ? 'retry-account' : 'retry-account-at-limit');
    const client = await openSdk(t, fixture, 'Local');
    try {
      const submissionRef = client.newSubmission({nonce: 'hubspot-retry-account'});
      const run = await client.startSource(sql, {format: 'sql', submissionRef});
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      const retried = [expectedRequests[0], ...expectedRequests];
      if (enoughRequests) {
        assertSucceeded(state);
        assert.deepEqual(await run.result('records').all(), rows);
        assert.deepEqual(fixture.observed(), retried);
      } else {
        assert.equal(state.status, 'failed', JSON.stringify(state));
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_EXECUTION_LIMIT',
          message: 'Source read exceeded its request limit'});
        await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable'});
        assert.deepEqual(fixture.observed(), retried.slice(0, -1));
      }
    } finally {
      await client.close();
    }
    fixture.scratch.passed();
  });
}

for (const transport of ['Local', 'HTTPS'] as const) {
  test(`Adopted HubSpot CLI and ${transport} SDK share exact paged rows and cold Run results`, async t => {
    const fixture = await adopt(t, 'allowed');
    const {configuration, observed} = fixture;
    const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local',
      '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
    const first = 'hubspot-cli';
    const original = await native('new-submission', '--request-id', first);
    await Promise.all([
      writeFile(join(configuration, 'cli-submission.json'), original.stdout, {flag: 'wx'}),
      writeFile(join(configuration, 'companies.json'), JSON.stringify(program(first)), {flag: 'wx'}),
    ]);
    const run = native('run', '--program-file', 'companies.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', 'cli-submission.json', '--request-id', first, '--operation-attempt-id', 'hubspot-cli-read');
    assert.notEqual(run.child.pid, process.pid);
    await run;
    const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', 'cli-submission.json')).stdout);
    assert.equal(lookup.phase, 'ready');
    assert.deepEqual(observed(), expectedRequests);

    const client = await openSdk(t, fixture, transport);
    let sdkRef: RunReference;
    let sdkState: RunState;
    try {
      const cold = await client.attach(lookup.ref as RunReference);
      assert.deepEqual(cold.ref, lookup.ref);
      assertSucceeded(await cold.status());
      assert.deepEqual((await cold.result('records').describe()).columns, columns);
      assert.deepEqual(await cold.result('records').all(), rows);
      const check = await client.check(sql, {kind: 'text', scope: 'bound_input', format: 'sql'});
      assert(check.outcome === 'completed', JSON.stringify(check));
      assert.equal(check.report.verdict, 'verified');
      assert.deepEqual(check.report.runnable, {verdict: 'yes', reasons: []});
      assert.equal(observed().length, 5);
      const submission = client.newSubmission({nonce: 'hubspot-sdk'});
      const execution = await client.startSource(sql, {format: 'sql', submissionRef: submission});
      sdkRef = execution.ref;
      sdkState = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assertSucceeded(sdkState);
      assert.deepEqual(await execution.result('records').all(), rows);
      const repeated = await client.startSource(sql, {format: 'sql', submissionRef: submission});
      assert.deepEqual(repeated.ref, sdkRef);
      assert.deepEqual(await repeated.result('records').all(), rows);
      await Promise.all([
        writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(sdkRef), {flag: 'wx'}),
        writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(submission), {flag: 'wx'}),
      ]);
    } finally {
      await client.close();
    }
    assert.deepEqual(observed(), [...expectedRequests, ...expectedRequests]);
    const input = ['--ref-file', 'sdk-run.json', '--submission-ref-file', 'sdk-submission.json'];
    const cold = JSON.parse((await native('status', ...input, '--json')).stdout);
    assert.deepEqual(cold.ref, sdkRef);
    assert.equal(cold.state.run_id, sdkState.run_id);
    assertSucceeded(cold.state);
    const delivery = await native('read', ...input, '--result-name', 'records', '--attempt-id', 'hubspot-sdk-cold-read',
      '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
    assert.deepEqual(delivery.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
    assert.deepEqual(observed(), [...expectedRequests, ...expectedRequests]);
    fixture.scratch.passed();
  });
}

const rejectedReads = [
  {outcome: 'missing-account', title: 'a data grant without account access',
    code: 'ACTQL_E_SOURCE_CREDENTIAL_DENIED', requests: 0},
  {outcome: 'changed-properties', title: 'schema drift after accepting the final page',
    code: 'ACTQL_E_SOURCE_INVALID_RESPONSE', requests: 5},
  {outcome: 'duplicate-key', title: 'a duplicate record id across pages',
    code: 'ACTQL_E_SOURCE_INVALID_RESPONSE', requests: 4},
  {outcome: 'cursor-at-limit', title: 'a remaining cursor at the row limit',
    code: 'ACTQL_E_SOURCE_ROW_LIMIT', requests: 4},
  {outcome: 'overfull-page', title: 'a provider page larger than requested',
    code: 'ACTQL_E_EXECUTION_LIMIT', requests: 3},
  {outcome: 'lost-page', title: 'a lost provider page without another send',
    code: 'ACTQL_E_SOURCE_READ_UNAVAILABLE', requests: 3},
] as const;

for (const {outcome, title, code, requests} of rejectedReads) {
  test(`Adopted HubSpot refuses ${title}`, async t => {
    const fixture = await adopt(t, outcome);
    const client = await openSdk(t, fixture, 'Local');
    try {
      const submissionRef = client.newSubmission({nonce: 'hubspot-refusal'});
      const run = await client.startSource(sql, {format: 'sql', submissionRef});
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assert.equal(state.status, 'failed', JSON.stringify(state));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.terminal_error?.code, code);
      await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable'});
      const repeated = await client.startSource(sql, {format: 'sql', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      assert.deepEqual(await repeated.status(), state);
      assert.deepEqual(fixture.observed(), expectedRequests.slice(0, requests));
    } finally {
      await client.close();
    }
    fixture.scratch.passed();
  });
}

test('Adopted HubSpot keeps a 102-column declared Source and its complete result', async t => {
  const fixture = await adopt(t, 'wide');
  const {configuration, observed} = fixture;
  const client = await openSdk(t, fixture, 'Local');
  const expected = rows.map(row => ({...row, ...fixture.extras}));
  let ref: RunReference;
  let state: RunState;
  try {
    const fields = ['id', 'amount', 'tags', ...fixture.extraNames];
    assert.equal(fields.length, 102);
    const query = `SELECT ${fields.join(', ')} FROM hubspot.companies |> RESULT records`;
    const submission = client.newSubmission({nonce: 'hubspot-wide'});
    const run = await client.startSource(query, {format: 'sql', submissionRef: submission});
    state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    ref = run.ref;
    assertSucceeded(state);
    const result = run.result('records');
    assert.equal((await result.describe()).columns?.length, 102);
    assert.deepEqual(await result.all(), expected);
    assert.deepEqual(observed().map(({method, path, authorized}) => {
      assert(path, 'HubSpot served a request without a target');
      const url = new URL(path, 'https://fixture.invalid');
      return {method, path: url.pathname, continuation: url.searchParams.has('after'), authorized};
    }), [
      {method: 'GET', path: '/account-info/v3/details', continuation: false, authorized: true},
      {method: 'GET', path: '/crm/v3/properties/companies', continuation: false, authorized: true},
      {method: 'GET', path: '/crm/v3/objects/companies', continuation: false, authorized: true},
      {method: 'GET', path: '/crm/v3/objects/companies', continuation: true, authorized: true},
      {method: 'GET', path: '/crm/v3/properties/companies', continuation: false, authorized: true},
    ]);
    await Promise.all([
      writeFile(join(configuration, 'wide-run.json'), JSON.stringify(ref), {flag: 'wx'}),
      writeFile(join(configuration, 'wide-submission.json'), JSON.stringify(submission), {flag: 'wx'}),
    ]);
  } finally {
    await client.close();
  }

  const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local',
    '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
  const input = ['--ref-file', 'wide-run.json', '--submission-ref-file', 'wide-submission.json'];
  const cold = native('status', ...input, '--json');
  assert.notEqual(cold.child.pid, process.pid);
  const snapshot = JSON.parse((await cold).stdout);
  assert.deepEqual(snapshot.ref, ref);
  assert.equal(snapshot.state.run_id, state.run_id);
  assertSucceeded(snapshot.state);
  const read = native('read', ...input, '--result-name', 'records', '--attempt-id', 'hubspot-wide-cold-read',
    '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
  assert.notEqual(read.child.pid, process.pid);
  assert.deepEqual((await read).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expected);
  assert.equal(observed().length, 5);
  fixture.scratch.passed();
});
