import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import type {ObservationRecord} from '@actql/local-node/observation';
import {createHash} from 'node:crypto';
import {mkdtemp, mkdir, writeFile, rm, symlink, realpath, rename} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {loadExternalRestModules, resolveExternalRestModules, verifyExternalRestTarballs} from './installed-modules.mjs';
import * as normalCohort from './installed-modules.mjs';
import {externalRestConfiguration} from './configuration.mjs';
import {externalRestProvider} from './provider.fixture.mjs';
import {notionUsersProvider,notionUsersProgram} from './notion-users.fixture.mjs';
import {installedFamilyProviderRoute} from './fixture-source/adapters/host-node/fixtures/installed-family-scenario.fixture.mjs';
import {resolveInstalledCompletionModules} from './timed-installed-context.fixture.mjs';
import {createTimedLogicalObservation, assertTimedLogicalObservation} from './logical-observation.fixture.mjs';

test('Notion normal fixture refuses wrong query and unobserved version before claiming its wire oracle', () => {
  const provider=notionUsersProvider();
  assert.throws(()=>provider.handle({method:'GET',target:'/v1/users?page_size=100'}));
  assert.deepEqual(provider.requests(),[]);
  const first=JSON.parse(provider.handle({method:'GET',target:'/v1/users?page_size=2'}).body);
  assert.equal(first.object,'list');assert.equal(first.has_more,true);
  assert.equal(first.next_cursor,'next e\u0301+東京');
  const second=JSON.parse(provider.handle({method:'GET',
    target:'/v1/users?page_size=1&start_cursor=next%20e%CC%81%2B%E6%9D%B1%E4%BA%AC'}).body);
  assert.equal(second.has_more,false);assert.equal(second.next_cursor,null);
  assert.throws(()=>provider.assertRequests([{authorized:true,headers:{}},{authorized:true,headers:{}}]));
  provider.assertRequests([{authorized:true,headers:{'notion-version':'2026-03-11'}},
    {authorized:true,headers:{'notion-version':'2026-03-11'}}]);
  assert.equal(notionUsersProgram('notion-users').stages[0].inputs.users.resource,'users');
});

test('Notion normal built-in resolution is explicit and never substitutes an external package', async t => {
  const f=await fixture(t);
  const selected=await resolveExternalRestModules({consumerRoot:f.consumerRoot,builtin:'notion'});
  assert.equal(selected.connector,undefined);assert(selected.node.includes('/node_modules/@actql/node/'));
  const conflictingSelection = {consumerRoot: f.consumerRoot, builtin: 'notion', connectorPackage: '@actql-connectors/acme'} as const;
  await assert.rejects(resolveExternalRestModules(
    conflictingSelection as unknown as Parameters<typeof resolveExternalRestModules>[0]));
});

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-rest-module-resolution-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const consumerRoot = join(root, 'consumer');await mkdir(consumerRoot);
  await writeFile(join(consumerRoot, 'package.json'), '{"private":true,"type":"module"}');
  const modules = join(consumerRoot, 'node_modules');
  const put = async (name: string, parent = modules) => {
    const path = join(parent, name);await mkdir(path, {recursive: true});
    await writeFile(join(path, 'package.json'), JSON.stringify({name, version: '0.0.0-test',
      type: 'module', exports: './index.mjs'}));
    await writeFile(join(path, 'index.mjs'), 'throw new Error("A source-only resolver must not import this module");\n');
    return path;
  };
  for (const name of ['@actql/node', '@actql/local-node', '@actql/sdk', '@actql-connectors/acme']) await put(name);
  return {root, consumerRoot, modules, put};
}

// Authored caller-oracle DATA, not Core issuance or ordinary runtime evidence.
function logicalMetadataOriginals() {
  const ref = {namespaceId: 'authored', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${'b'.repeat(64)}`};
  const key = {version: 'actql-logical-step-key/0.1', stage_ordinal: 0,
    occurrence: {kind: 'operation', operation_ordinal: 2},
    compiled_plan_cid: `sha256:${'c'.repeat(64)}`, self_cid: `sha256:${'d'.repeat(64)}`};
  const explanation = {run_ref: ref, explanation: {state: 'projected', facts: {steps: [{key}]}}};
  const record = (event: string, extra: Record<string, unknown> = {}) => ({operation: 'compute', event, attributes: {
    'actql.operation': 'compute', 'actql.event': event, 'actql.observation.version': 'actql-observation/0.1',
    'actql.run.definition_cid': ref.runDefinitionCid, 'actql.run.id': 'authored-run',
    'actql.task.ordinal': 17, ...extra} as Record<string, unknown>});
  const snapshot = {status: {closed: true, cleanupPending: false}, records: [
    record('task_completed'), record('logical_boundary_observed', {
      'actql.logical_step.key': JSON.stringify(key), 'actql.logical_boundary.phase': 'settled'}),
    record('logical_boundary_unavailable', {'actql.logical_boundary.reason': 'not_projected'}),
  ]};
  return {ref, explanation, snapshot};
}

test('timed logical observation oracle preserves full original keys and explicit unprojected boundaries', () => {
  const {snapshot, explanation, ref} = logicalMetadataOriginals();
  assert.deepEqual(assertTimedLogicalObservation(snapshot, explanation, ref, 'authored-run', 'read'), {
    phase: 'read', deliveredBoundaries: 2, projected: 1, notProjected: 1,
    logicalCompletionClaimed: false, internalRequestIdentityObserved: false, newSampleOrControl: false});
  assert.equal(assertTimedLogicalObservation({...snapshot, records: []}, explanation,
    ref, 'authored-run', 'saved').deliveredBoundaries, 0);
  const mutations: ((value: typeof snapshot) => void)[] = [
    value => {value.records = [];},
    value => {value.status.closed = false;},
    value => {value.status.cleanupPending = true;},
    value => {value.records[1].attributes['actql.run.definition_cid'] = 'foreign';},
    value => {value.records[1].attributes['actql.logical_step.key'] = JSON.stringify({
      ...JSON.parse(value.records[1].attributes['actql.logical_step.key'] as string), stage_ordinal: 9});},
    value => {value.records[1].attributes['source.body'] = 'must not disclose';},
    value => {value.records[2].attributes['actql.logical_step.key'] = '{}';},
  ];
  for (const mutate of mutations) {
    const changed = structuredClone(snapshot); mutate(changed);
    assert.throws(() => assertTimedLogicalObservation(changed, explanation, ref, 'authored-run', 'read'));
  }
  assert.throws(() => assertTimedLogicalObservation(snapshot, explanation, ref, 'authored-run', 'saved'));
});

test('timed logical observation recorder copies bounded DATA without retaining delivery originals', () => {
  type Options = Parameters<Parameters<typeof createTimedLogicalObservation>[0]>[0];
  const fixture: {options?: Options} = {};
  const selected = createTimedLogicalObservation(value => {
    fixture.options = value;
    return {status: () => ({closed: true, cleanupPending: false})};
  });
  const {options} = fixture;
  assert(options);
  assert.deepEqual(options.include, ['compute']);
  assert.deepEqual(options.correlation, {include: ['run', 'task']});
  const record = {version: 'actql-observation/0.1' as const, operation: 'compute' as const,
    event: 'authored', sequence: 1, observedAt: 0, monotonicAt: 0, attributes: {field: 'original'}};
  options.deliver(record); record.attributes.field = 'changed';
  assert.equal(selected.snapshot().records[0].attributes.field, 'original');
  // The recorder also bounds malformed input from an untyped caller.
  options.deliver({oversized: 'x'.repeat(4097)} as unknown as ObservationRecord);
  const {records, failure} = selected.snapshot();
  assert.equal(records.length, 1);
  assert(failure);
  assert.equal(failure.message, 'LogicalObservationFixtureByteLimit');
});

test('timed observation resolves only the selected installed public namespace without importing it', async t => {
  const missing = await fixture(t);
  assert.equal(Object.hasOwn(await resolveInstalledCompletionModules(missing.consumerRoot), 'observation'), false);
  await assert.rejects(resolveInstalledCompletionModules(missing.consumerRoot, {observation: true}),
    {code: 'ERR_PACKAGE_PATH_NOT_EXPORTED'});
  // A distinct synthetic installation avoids Node's package-metadata cache;
  // the ordinary collector never rewrites an installed package's exports.
  const f = await fixture(t), host = join(f.modules, '@actql/local-node');
  await writeFile(join(host, 'package.json'), JSON.stringify({name: '@actql/local-node',
    type: 'module', exports: {'.': './index.mjs', './observation': './observation.mjs'}}));
  await writeFile(join(host, 'observation.mjs'), 'throw new Error("Source preflight must not import product");\n');
  const original = await resolveInstalledCompletionModules(f.consumerRoot);
  const selected = await resolveInstalledCompletionModules(f.consumerRoot, {observation: true});
  assert.deepEqual(selected, {...original, observation: join(host, 'observation.mjs')});
  await rename(join(host, 'observation.mjs'), join(f.root, 'outside.mjs'));
  await symlink(join(f.root, 'outside.mjs'), join(host, 'observation.mjs'));
  await assert.rejects(resolveInstalledCompletionModules(f.consumerRoot, {observation: true}),
    /CompletionWorkspaceAliasRefused/);
});

async function selectedBlobs(t: TestContext) {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-rest-tar-preflight-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const packages = [];
  for (const name of ['@actql/client-wire', '@actql/local-node', '@actql/node', '@actql/run-host-core', '@actql/sdk']) {
    // These are digest fixture bytes, not archives or product software.
    const bytes = Buffer.from('independent digest fixture: ' + name);
    const file = name.slice(7) + '.tgz';
    await writeFile(join(root, file), bytes);
    packages.push({name, file, bytes: bytes.length,
      sha256: createHash('sha256').update(bytes).digest('hex'),
      integrity: 'sha512-' + createHash('sha512').update(bytes).digest('base64')});
  }
  return {root, manifestPath: join(root, 'manifest.json'), manifest: {packages}};
}

async function qualifiedArchiveOffer(t: TestContext) {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-rest-normal-offer-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const artifacts = join(root, 'artifacts');await mkdir(artifacts);
  const source = 'a'.repeat(40), tree = 'b'.repeat(40), tarballs = [], expected = [];
  for (const name of ['client-wire', 'sdk', 'run-host-core', 'local-node', 'node']) {
    const stage = join(root, name), directory = join(stage, 'package');
    await mkdir(directory, {recursive: true});
    const contents = {'index.mjs': 'throw new Error("Synthetic package exports must not execute");\n',
      'package.json': JSON.stringify({name: '@actql/' + name, version: '0.0.0-test', type: 'module'})};
    for (const [file, body] of Object.entries(contents)) await writeFile(join(directory, file), body, {mode: 0o600});
    const file = 'actql-' + name + '-0.0.0-development.tgz';
    execFileSync('tar', ['-czf', join(artifacts, file), '-C', stage, 'package']);
    const bytes = await (await import('node:fs/promises')).readFile(join(artifacts, file));
    tarballs.push({package: name, file, bytes: bytes.length,
      sha256: createHash('sha256').update(bytes).digest('hex'),
      sha512: createHash('sha512').update(bytes).digest('hex')});
    expected.push({name: '@actql/' + name, files: Object.entries(contents).map(([path, body]) => ({
      path, bytes: Buffer.byteLength(body), mode: 0o600,
      sha256: createHash('sha256').update(body).digest('hex')}))});
  }
  const manifestPath = join(artifacts, 'packed-client-packages.json');
  const manifest = JSON.stringify({revision: source,
    tarballs: Object.fromEntries(tarballs.map(row => [row.package, row.sha256]))}, null, 2) + '\n';
  await writeFile(manifestPath, manifest);
  const offer = {source, tree, producerReturnCode: 0, sourceClean: true, manifest: manifestPath,
    manifestBytes: Buffer.byteLength(manifest), manifestSHA256: createHash('sha256').update(manifest).digest('hex'), tarballs};
  const selected = async (value = offer, name = 'qualified-offer.json') => {
    const path = join(root, name), bytes = JSON.stringify(value, null, 2) + '\n';
    await writeFile(path, bytes);
    return {manifestPath: path, manifestSha256: createHash('sha256').update(bytes).digest('hex'),
      sourceSha: source, sourceTree: tree};
  };
  return {root, artifacts, manifestPath, manifest, offer, expected, selected};
}

test('REST normal cohort consumes the original qualified offer and bound producer manifest without importing packages', async t => {
  const f = await qualifiedArchiveOffer(t), selected = await f.selected();
  const cohort = await normalCohort.prepareExternalRestCohort(selected);
  assert.equal(cohort.manifest.sourceSha, selected.sourceSha);
  assert.equal(cohort.manifest.sourceTree, selected.sourceTree);
  assert.equal(cohort.artifactManifestPath, f.manifestPath);
  assert.deepEqual(cohort.manifest.packages.map(({name, files}) => ({name, files})), f.expected);
  assert.equal(await (await import('node:fs/promises')).readFile(f.manifestPath, 'utf8'), f.manifest);
  assert.equal(cohort.originalBindings.length, 2);
});

test('REST normal cohort refuses mismatched source tree manifest digests SRI and package membership', async t => {
  const f = await qualifiedArchiveOffer(t);
  const mutations: ((value: typeof f.offer) => void)[] = [value => {value.source = 'c'.repeat(40);}, value => {value.tree = 'c'.repeat(40);},
    value => {value.manifestSHA256 = '0'.repeat(64);}, value => {value.tarballs[0].sha512 = '0'.repeat(128);},
    value => {value.tarballs.pop();}, value => {value.tarballs[1] = value.tarballs[0];},
    value => {value.tarballs[0].file = '../escaped.tgz';}];
  for (const [index, mutate] of mutations.entries()) {
    const changed = structuredClone(f.offer);mutate(changed);
    await assert.rejects(normalCohort.prepareExternalRestCohort(await f.selected(changed, `bad-${index}.json`)));
  }
});

test('REST normal cohort preserves existing full inventory manifests and refuses changed declared payloads', async t => {
  const f = await qualifiedArchiveOffer(t);
  const full = {sourceSha: f.offer.source, sourceTree: f.offer.tree,
    packages: f.offer.tarballs.map((row, index) => ({name: '@actql/' + row.package, file: row.file,
      bytes: row.bytes, sha256: row.sha256,
      integrity: 'sha512-' + Buffer.from(row.sha512, 'hex').toString('base64'), files: f.expected[index].files}))};
  // The existing installed-payload verifier compares inventories by path;
  // their incidental array order is not a new admission rule.
  full.packages[0].files.reverse();
  const path = join(f.artifacts, 'normal-packages.json');
  const select = async (value: typeof full) => {
    const bytes = JSON.stringify(value);await writeFile(path, bytes);
    return {manifestPath: path, manifestSha256: createHash('sha256').update(bytes).digest('hex'),
      sourceSha: full.sourceSha, sourceTree: full.sourceTree};
  };
  const actual = await normalCohort.prepareExternalRestCohort(await select(full));
  assert.deepEqual(actual.manifest, full);assert.equal(actual.artifactManifestPath, path);
  full.packages[0].files[0].sha256 = '0'.repeat(64);
  await assert.rejects(normalCohort.prepareExternalRestCohort(await select(full)));
});

test('REST selected tar preflight verifies all five exact offered digests without importing or installing software', async t => {
  const f = await selectedBlobs(t);
  assert.deepEqual(await verifyExternalRestTarballs(f.manifest, f.manifestPath),
    f.manifest.packages.map(({name, file, bytes, sha256, integrity}) =>
      ({name, path: join(f.root, file), bytes, sha256, integrity})));
});

test('REST selected tar preflight refuses changed bytes, wrong SRI, escaped paths and incomplete cohorts', async t => {
  const f = await selectedBlobs(t), pkg = f.manifest.packages[0];
  const wrongSri = structuredClone(f.manifest);
  wrongSri.packages[0].integrity = 'sha512-' + Buffer.alloc(64).toString('base64');
  await assert.rejects(verifyExternalRestTarballs(wrongSri, f.manifestPath));
  const escaped = structuredClone(f.manifest);escaped.packages[0].file = '../client-wire.tgz';
  await assert.rejects(verifyExternalRestTarballs(escaped, f.manifestPath));
  await assert.rejects(verifyExternalRestTarballs({packages: f.manifest.packages.slice(1)}, f.manifestPath));
  await writeFile(join(f.root, pkg.file), Buffer.alloc(pkg.bytes));
  await assert.rejects(verifyExternalRestTarballs(f.manifest, f.manifestPath));
});

test('REST ordinary module preflight resolves one installed Node SDK and Host without executing fake exports', async t => {
  const f = await fixture(t);
  const paths = await resolveExternalRestModules({consumerRoot: f.consumerRoot, connectorPackage: '@actql-connectors/acme'});
  assert.deepEqual(paths, {node: join(f.modules, '@actql/node/index.mjs'),
    host: join(f.modules, '@actql/local-node/index.mjs'), sdk: join(f.modules, '@actql/sdk/index.mjs'),
    connector: join(f.modules, '@actql-connectors/acme/index.mjs')});
});

test('REST ordinary preflight refuses a second SDK namespace or workspace entry before imports', async t => {
  const f = await fixture(t), nested = join(f.modules, '@actql/local-node/node_modules');
  await f.put('@actql/sdk', nested);
  await assert.rejects(resolveExternalRestModules({consumerRoot: f.consumerRoot, connectorPackage: '@actql-connectors/acme'}),
    /StandardRestSdkNamespaceMismatch/u);
  await rm(nested, {recursive: true});
  await rm(join(f.modules, '@actql/node'), {recursive: true});
  const outside = await f.put('@actql/node', join(f.root, 'workspace'));
  await symlink(outside, join(f.modules, '@actql/node'));
  await assert.rejects(resolveExternalRestModules({consumerRoot: f.consumerRoot, connectorPackage: '@actql-connectors/acme'}),
    /StandardRestWorkspaceAliasRefused/u);
});

test('REST installed entrance loads the actual lazy installation and preserves its original import failure', async t => {
  const f = await fixture(t);
  await writeFile(join(f.modules, '@actql/node/index.mjs'), 'export function connect() {throw new Error("NoHostInMechanism");}\n');
  await writeFile(join(f.modules, '@actql/local-node/index.mjs'), 'export const createInstalledConnectorTable = entries => ({entries});\n');
  await writeFile(join(f.modules, '@actql/sdk/index.mjs'), 'export function getSubmissionInput() {}\n');
  await writeFile(join(f.modules, '@actql-connectors/acme/index.mjs'),
    'export const installedConnectors = [{source:{async load(){throw new Error("OriginalGeneratedInstallationImportFailure");}}}];\n');
  await assert.rejects(loadExternalRestModules({consumerRoot: f.consumerRoot,
    connectorPackage: '@actql-connectors/acme'}), /OriginalGeneratedInstallationImportFailure/u);
});

test('REST installed entrance checks every generated installation export before Host construction', async t => {
  const f = await fixture(t);
  await writeFile(join(f.modules, '@actql/node/index.mjs'), 'export function connect() {throw new Error("NoHostInMechanism");}\n');
  await writeFile(join(f.modules, '@actql/local-node/index.mjs'), 'export const createInstalledConnectorTable = entries => ({entries});\n');
  await writeFile(join(f.modules, '@actql/sdk/index.mjs'), 'export function getSubmissionInput() {}\n');
  await writeFile(join(f.modules, '@actql-connectors/acme/index.mjs'),
    'export const installedConnectors = [{source:{async load(){return {check(){},identityParts(){},load(){},publish(){}};}}}];\n');
  const loaded = await loadExternalRestModules({consumerRoot: f.consumerRoot,
    connectorPackage: '@actql-connectors/acme'});
  assert.deepEqual(loaded.loadedInstallationExports, ['check', 'identityParts', 'load', 'publish']);
  // The synthetic installed module in this case returns a plain entries table.
  const originalTable: unknown = loaded.connectorTable;
  assert(originalTable && typeof originalTable === 'object' && 'entries' in originalTable);
  assert(Array.isArray(originalTable.entries));
  assert.equal(originalTable.entries.length, 1);
});

test('REST ordinary preflight refuses a symlinked module root before any product import', async t => {
  const f = await fixture(t), workspace = join(f.root, 'workspace');
  await mkdir(workspace);
  const shared = join(workspace, 'node_modules');
  await rename(f.modules, shared);
  await symlink(shared, f.modules);
  await assert.rejects(resolveExternalRestModules({consumerRoot: f.consumerRoot,
    connectorPackage: '@actql-connectors/acme'}), /StandardRestWorkspaceAliasRefused/u);
});

test('REST application DATA preserves explicit Account and original CA/key paths without tuning or service ports', () => {
  const account = '{"version":"fixture-only","entries":[]}\n';
  const family = {scenario: {id: 'fresh-authored-fixture'},
    paths: {project: '/PREPARED/project', state: '/PREPARED/state', credentialJournal: '/PREPARED/credentials'},
    keys: {credentialAuthority: {privateKeyPath: '/PREPARED/keys/credential.key'}},
    resourceHttps: {origin: 'https://127.0.0.1:1234', caPath: '/PREPARED/tls/ca.crt'},
    accountConfigurationWire: account};
  const data = externalRestConfiguration(family, {connectorId: 'rest-acme', profileVersion: 'actql-installed-acme-rest-source/0.1'});
  assert.deepEqual(Object.keys(data.files['rest-source.json']).sort(),
    ['accountConfigurationWire', 'connectorId', 'siteProfilePath', 'version']);
  assert.equal(data.files['rest-source.json'].accountConfigurationWire, account);
  assert.equal(data.installation.authorization.accountConfiguration, account);
  assert.equal(data.files['rest-site.json'].caPath, family.resourceHttps.caPath);
  assert.equal(data.files['rest-site.json'].credentialPrivateKeyPath, family.keys.credentialAuthority.privateKeyPath);
  assert.equal(data.files['rest-site.json'].apiOrigin, family.resourceHttps.origin);
  for (const name of ['limits', 'maxCaBytes', 'capacity', 'service', 'funder', 'sign']) {
    assert.equal(Object.hasOwn(data.files['rest-source.json'], name), false);
    assert.equal(Object.hasOwn(data.installation, name), false);
  }
});

function restExchange(path: string) {
  const {pathname, searchParams} = new URL(path, 'https://fixture.invalid');
  return {method: 'GET', path, body: '', pathname, query: Object.fromEntries(searchParams),
    headers: {}, authorized: true};
}

test('REST provider DATA fits the unchanged shared route and keeps independent paged/error/byte oracles', async () => {
  const provider = externalRestProvider(), route = installedFamilyProviderRoute(provider);
  const first = await route.handle(restExchange('/v1/customers'));
  assert.equal(first.status, 200);
  assert(typeof first.body === 'string');
  assert.deepEqual(JSON.parse(first.body), {data: [{id: 'alpha', amount: 7, note: 'e\u0301'},
    {id: 'beta', amount: 2, note: '東京'}], next_cursor: 'page-2'});
  const second = await route.handle(restExchange('/v1/customers?after=page-2'));
  assert(typeof second.body === 'string');
  assert.deepEqual(JSON.parse(second.body), {data: [{id: 'gamma', amount: 11, note: ''}], next_cursor: null});
  provider.assertRequests();
  const error = await installedFamilyProviderRoute(externalRestProvider({mode: 'provider-error'}))
    .handle(restExchange('/v1/customers'));
  assert.equal(error.status, 503);assert.equal(error.body, '{"error":"unavailable"}');
  const oversized = await installedFamilyProviderRoute(externalRestProvider({mode: 'oversized'}))
    .handle(restExchange('/v1/customers'));
  assert(typeof oversized.body === 'string');
  assert.equal(Buffer.byteLength(oversized.body), 257);
});
