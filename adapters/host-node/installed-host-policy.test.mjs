import {boundConstructionActualFixture} from './fixtures/bound-construction-actual.fixture.mjs';
import {canonicalJson, contentCid} from './local-account-config.mjs';
import {installedScope} from '../../scripts/fixtures/host-capacity-policy-scope.mjs';
import {composeInstalledSourceEnvironment, readInstalledHostEnvironment}
  from './installed-funded-environment.mjs';
import {installedSourceConfigurationReader, completeInstalledSourceInitialization}
  from './installed-host-services.mjs';
import {captureSourceAliasConstruction} from './source-alias-construction.mjs';
import {sourceAliasPublication, sourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {prepareInstalledSourceCheckpointInventory} from './installed-source.mjs';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, access} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {createRequire} from 'node:module';
import {writeFile} from 'node:fs/promises';
import {analyticFrameParameterCapacity, analyticFrameParameterSuccesses}
  from '../../scripts/fixtures/analytic-frame-parameter-source-input.mjs';
import {userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {DatabaseSync} from 'node:sqlite';
import test, {after} from 'node:test';
import './request-memory-policy.test.mjs';
import {connect as connectRemote} from '../../packages/sdk/index.mjs';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';
const connect = options => options.mode === 'local'
  ? connectEmbeddedLocal(options) : connectRemote(options);
import {snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy,
  selectInstalledHostEnvironment} from './installed-host-policy.mjs';
import {composeInstalledCheckEnvironment} from './installed-check-environment.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

const baseWire = (await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8')).trimEnd();
const base = JSON.parse(baseWire), policy = base.host_policy_profile.capacity;
const canonical = value => Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object' ? '{' + Object.keys(value).sort()
    .map(key => JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}' : JSON.stringify(value);
const hash = value => 'sha256:' + createHash('sha256').update(value).digest('hex');
const expectedScope = (directory, selected) => hash(JSON.stringify({
  version: 'actql-local-owner-scope/0.1', root: directory, principalId: userInfo().username,
  ...(selected === undefined ? {} : {hostCapacityPolicyCid: hash(canonical({max_graph_construction_edges: 1000,
    max_graph_construction_input_rows: 1000, max_graph_construction_nodes: 1000, ...selected}))}),
}));
const scratch = new URL('../../_build/installed-host-policy/', import.meta.url).pathname;
await mkdir(scratch, {recursive: true});
const tls = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'key.pem', '-out', 'cert.pem', '-days', '1', '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: tls, stdio: 'ignore'});
const key = await readFile(join(tls, 'key.pem')), cert = await readFile(join(tls, 'cert.pem'));
const originalCertificates = getCACertificates('default');
setDefaultCACertificates([...originalCertificates, cert.toString('utf8')]);
after(async () => {setDefaultCACertificates(originalCertificates); await rm(tls, {recursive: true, force: true});});

const invalidPolicies = () => [null, [], {}, {...policy, version: 'future'},
  {...policy, unknown_capacity: 1}, {...policy, max_effect_items: undefined},
  ...[0, -1, -0, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1, new Number(1)]
    .map(value => ({...policy, max_effect_items: value})),
  {...policy, get max_effect_items() {throw new Error('private getter');}},
];
test('Host lookup selection validates finite ceilings without adapter policy substitution', () => {
  let reads = 0;
  const lookup = {version: 'actql-lookup-execution-policy/0.1', max_network_attempts_per_request: 3,
    max_request_bytes_per_attempt: 4096, max_total_request_bytes: 32768,
    max_total_response_bytes: 32768, max_total_decoded_response_bytes: 32768,
    get max_total_duration_ms() {reads++; return 30000;}};
  const snapshot = snapshotHostLookupExecutionPolicy(lookup);
  assert.equal(reads, 1);
  assert.ok(Object.isFrozen(snapshot));
  assert.equal(snapshotHostLookupExecutionPolicy(snapshot), snapshot);
  assert.equal(snapshotHostLookupExecutionPolicy(undefined), undefined);
  for (const invalid of [null, [], {}, {...snapshot, version: 'future'},
    {...snapshot, extra: 1}, {...snapshot, max_total_request_bytes: undefined},
    ...[0, -1, -0, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]
      .map(max_total_response_bytes => ({...snapshot, max_total_response_bytes}))]) {
    assert.throws(() => snapshotHostLookupExecutionPolicy(invalid),
      {code: 'InvalidInstalledHostLookupExecutionPolicy'});
  }
  const selected = selectInstalledHostEnvironment(moon, baseWire, undefined, snapshot);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.lookup_execution, snapshot);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.capacity, policy);
  assert.equal(composeInstalledCheckEnvironment(moon, selected, selected, undefined), selected);
  assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, selected, undefined),
    {code: 'InstalledCheckEnvironmentConflict'});
});
test('Host capacity selection snapshots the complete registered contract once', () => {
  let reads = 0;
  const source = {...policy, get max_effect_items() {reads++; return 1234;}};
  const snapshot = snapshotHostCapacityPolicy(source);
  assert.deepEqual(snapshot, {...policy, max_effect_items: 1234});
  assert.equal(reads, 1);
  assert.ok(Object.isFrozen(snapshot));
  assert.equal(snapshotHostCapacityPolicy(snapshot), snapshot);
  for (const value of invalidPolicies()) assert.throws(() => snapshotHostCapacityPolicy(value),
    {code: 'InvalidInstalledHostCapacityPolicy'});
  const inherited = Object.create(policy);
  assert.throws(() => snapshotHostCapacityPolicy(inherited), {code: 'InvalidInstalledHostCapacityPolicy'});
  const explicit = {...policy, max_graph_construction_nodes: 23,
    max_analytic_input_wire_bytes: 1048576, max_analytic_output_wire_bytes: 1048576,
    max_analytic_partition_wire_bytes: 1048576, max_analytic_frame_memberships: 10000};
  const selected = selectInstalledHostEnvironment(moon, baseWire, explicit);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.capacity, explicit);
  assert.equal(selectInstalledHostEnvironment(moon, baseWire, undefined), baseWire);
  assert.equal(composeInstalledCheckEnvironment(moon, selected, selected, undefined), selected);
  assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, selected, undefined),
    {code: 'InstalledCheckEnvironmentConflict'});
});

for (const entrance of ['local', 'https']) {
  test(`${entrance}: invalid explicit Host capacity is refused before creating a Host root`, async () => {
    for (const [index, selected] of invalidPolicies().entries()) {
      const directory = join(scratch, `${entrance}-invalid-${index}`);
      const promise = entrance === 'local' ? connect({mode: 'local', owner: 'local',
        installation: {directory, hostCapacityPolicy: selected}})
        : openInstalledRemoteHttpHost({directory, hostCapacityPolicy: selected,
          authenticate: () => userInfo().username});
      await assert.rejects(promise, {code: 'InvalidInstalledHostCapacityPolicy'});
      await assert.rejects(access(directory), {code: 'ENOENT'});
    }
  });
}

for (const initial of ['absent', 'undefined']) {
  test(`public Embedded Local captures ${initial} Host policy before installation identity awaits`, async t => {
    const directory = await mkdtemp(join(scratch, 'captured-default-'));
    const installation = {directory, ...(initial === 'undefined' ? {hostCapacityPolicy: undefined} : {})};
    const opening = connect({mode: 'local', owner: 'local', installation});
    installation.hostCapacityPolicy = {...policy, max_effect_items: 4321};
    const client = await opening;
    t.after(async () => {await client.close(); await rm(directory, {recursive: true, force: true});});
    const scope = await installedScope(directory);
    assert.equal(client.profile.scopeRef, scope);
    const run = await submit(client, client.newSubmission({nonce: 'policy-request'}));
    assert.equal(run.ref.authorityScopeCid, scope,
      '[host-policy:local-captured-absence]');
    const same = await connect({mode: 'local', owner: 'local', installation: {directory}});
    try {assert.equal(same.profile.scopeRef, scope);}
    finally {await same.close();}
    await assert.rejects(connect({mode: 'local', owner: 'local', installation}),
      {message: 'InstalledHostConfigurationMismatch'});
  });
}

async function submit(client, submissionRef) {
  const run = await client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef});
  assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  assert.deepEqual(await run.result('main').all(), [{n: 1}]);
  return run;
}
async function remote(t, directory, selected, mutate, extra = {}) {
  const opening = openInstalledRemoteHttpHost({directory, hostCapacityPolicy: selected,
    authorization: {accountConfiguration: canonical({version: 'actql-execution-account-config/0.1',
      account_id: 'host-policy-fixture', entries: [{entry_id: 'run-and-result', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read', 'write']}, exclusions: []}]})}, ...extra,
    authenticate: header => header === 'Bearer policy-token' ? userInfo().username : undefined});
  mutate?.();
  const host = await opening;
  const server = createServer({key, cert}, host.handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  let closed = false;
  const close = async () => {
    if (closed) return;
    closed = true;
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    await host.close();
  };
  t.after(close);
  return {client: await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`,
    token: 'policy-token'}), close};
}

test('public Embedded Local binds a pre-await policy snapshot and refuses a changed installation', async t => {
  const directory = await mkdtemp(join(scratch, 'local-'));
  const selected = {...policy, max_effect_items: 1234};
  let reads = 0;
  const original = {...policy};
  Object.defineProperty(original, 'max_effect_items', {enumerable: true, configurable: true,
    get() {reads++; return 1234;}});
  const opening = connect({mode: 'local', owner: 'local', installation: {directory, hostCapacityPolicy: original}});
  assert.equal(reads, 1, '[host-policy:host-pre-await]');
  Object.defineProperty(original, 'max_effect_items', {value: 4321});
  const client = await opening;
  t.after(() => client.close());
  const scope = await installedScope(directory);
  assert.equal(client.profile.scopeRef, scope);
  const submissionRef = client.newSubmission({nonce: 'policy-request'});
  const run = await submit(client, submissionRef);
  assert.equal(run.ref.authorityScopeCid, scope, '[host-policy:scope-binding]');
  const equivalent = Object.fromEntries(Object.entries(selected).reverse());
  const same = await connect({mode: 'local', owner: 'local', installation: {directory, hostCapacityPolicy: equivalent}});
  t.after(() => same.close());
  assert.deepEqual((await submit(same, submissionRef)).ref, run.ref);
  await assert.rejects(connect({mode: 'local', owner: 'local',
    installation: {directory, hostCapacityPolicy: {...selected, max_effect_items: 4321}}}),
  {message: 'InstalledHostConfigurationMismatch'});
  assert.equal(reads, 1);
});

test('public HTTPS restart keeps selected request identity and separates changed or default policy scopes', async t => {
  const directory = await mkdtemp(join(scratch, 'https-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const selected = {...policy, max_effect_items: 1234, max_graph_construction_nodes: 23};
  const supplied = {...selected};
  const first = await remote(t, directory, supplied, () => {supplied.max_effect_items = 4321;});
  const submissionRef = first.client.newSubmission({nonce: 'policy-request'});
  const original = await submit(first.client, submissionRef);
  assert.equal(original.ref.authorityScopeCid, expectedScope(directory, selected));
  await first.close();
  const resumed = await remote(t, directory, {...selected});
  assert.deepEqual((await submit(resumed.client, submissionRef)).ref, original.ref,
    '[host-policy:same-request-restart]');
  await resumed.close();
  const changed = {...selected, max_effect_items: 4321};
  const different = await remote(t, directory, changed);
  const differentRef = different.client.newSubmission({nonce: 'policy-request'});
  assert.equal((await different.client.lookupSubmission(differentRef)).kind, 'unresolvable');
  await assert.rejects(different.client.attach(original.ref), {code: 'ClientConnectionDenied'});
  const next = await submit(different.client, differentRef);
  assert.equal(next.ref.authorityScopeCid, expectedScope(directory, changed));
  assert.notEqual(next.ref.authorityScopeCid, original.ref.authorityScopeCid);
  await different.close();
  const defaults = await remote(t, directory, undefined);
  const defaultRef = defaults.client.newSubmission({nonce: 'policy-request'});
  assert.equal((await defaults.client.lookupSubmission(defaultRef)).kind, 'unresolvable');
  assert.equal(defaults.client.profile.scopeRef, expectedScope(directory, undefined));
  const historical = await submit(defaults.client, defaultRef);
  assert.equal(historical.ref.authorityScopeCid, expectedScope(directory, undefined),
    '[host-policy:historical-default-scope]');
  await defaults.close();
  const explicitDefault = await remote(t, directory, {...policy});
  const selectedDefault = await submit(explicitDefault.client, explicitDefault.client.newSubmission({nonce: 'policy-request'}));
  assert.equal(selectedDefault.ref.authorityScopeCid, expectedScope(directory, policy));
  assert.notEqual(selectedDefault.ref.authorityScopeCid, historical.ref.authorityScopeCid,
    '[host-policy:explicit-default-is-selected]');
  const journal = new DatabaseSync(join(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
  try {
    const requests = journal.prepare('SELECT authority_scope_cid, caller_request_id FROM client_requests').all();
    const intents = journal.prepare('SELECT authority_scope_cid, submission_id, nonce, phase FROM client_submitted_intents').all();
    const expectedScopes = new Set([expectedScope(directory, selected), expectedScope(directory, changed),
      expectedScope(directory, undefined), expectedScope(directory, policy)]);
    assert.equal(requests.length, 4);
    assert.deepEqual(new Set(requests.map(row => row.authority_scope_cid)), expectedScopes);
    assert.equal(intents.length, 4);
    assert.deepEqual(new Set(intents.map(row => row.authority_scope_cid)), expectedScopes);
    assert.ok(intents.every(row => row.nonce === 'policy-request' && row.phase === 'ready'));
    assert.deepEqual(new Set(requests.map(row => row.caller_request_id)),
      new Set(intents.map(row => row.submission_id)));
  } finally {journal.close();}
  await explicitDefault.close();
});


for (const entrance of ['local', 'https']) {
  test(`${entrance}: public installed analytic profile keeps its original explicit capacities and rows`, async t => {
    const root = await mkdtemp(join(scratch, `analytic-${entrance}-`));
    const directory = join(root, 'state'), database = join(root, 'records.duckdb');
    const selected = {...policy, ...analyticFrameParameterCapacity};
    assert.deepEqual(analyticFrameParameterCapacity, {
      max_analytic_input_wire_bytes: 10000, max_analytic_output_wire_bytes: 10000,
      max_analytic_partition_wire_bytes: 10000, max_analytic_frame_memberships: 10000});
    const item = analyticFrameParameterSuccesses.find(item =>
      item.name === 'analytic-frame-parameter-sql-distinct-widths');
    const {DuckDBInstance} = createRequire(new URL('../connectors/duckdb/node/package.json', import.meta.url))('@duckdb/node-api');
    const instance = await DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
      for (const row of item.sourceRows) await connection.run('INSERT INTO records VALUES (?, ?)', [row.id, row.amount]);
    } finally {connection.closeSync(); instance.closeSync();}
    const environment = JSON.parse(await readFile(new URL('./fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
    environment.host_policy_profile = {...base.host_policy_profile, capacity: selected};
    delete environment.evidence_bundle_cid;
    environment.evidence_bundle_cid = hash(canonical(environment));
    const view = environment.source_views[0];
    const sourceProfilePath = join(root, 'source.json');
    await writeFile(sourceProfilePath, JSON.stringify({
      version: 'actql-installed-duckdb-source/0.1', database, schema: 'main', table: 'records',
      sourceRef: 'connector://crm/main/r#v',
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
      queryAliases: [{name: 'records', sourceRef: 'connector://crm/main/r#v',
        sourceViewContractCid: view.contract_cid, schemaContractCid: view.output.schema.cid}],
      checkEnvironmentWire: canonical(environment),
      accountConfigurationWire: canonical({version: 'actql-execution-account-config/0.1',
        account_id: 'explicit-host-policy', entries: [{entry_id: 'read', outcome: 'allow',
          principal: {all: true}, connection: {all: true}, resource: {all: true},
          operation: {any_of: ['read']}, exclusions: []}]}),
    }));
    const host = entrance === 'https' ? await remote(t, directory, selected, undefined, {sourceProfilePath}) : undefined;
    const client = host?.client ?? await connect({mode: 'local', owner: 'local',
      installation: {directory, sourceProfilePath, hostCapacityPolicy: selected}});
    t.after(() => client.close());
    const run = await client.startSource(item.text, {format: item.format, submissionRef: client.newSubmission({nonce: 'analytic-original-profile'}),
      parameters: item.parameters, parameterDeclarations: item.parameterDeclarations});
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await run.result('main').all(), item.expected);
    assert.deepEqual((await run.result('main').describe()).columns, item.columns);
    assert.equal(run.ref.authorityScopeCid, expectedScope(directory, selected));
    await host?.close();
  });
}


test('default Local connection scopes separate roots and survive the same-root restart', async t => {
  const firstRoot = await mkdtemp(join(scratch, 'scope-first-'));
  const secondRoot = await mkdtemp(join(scratch, 'scope-second-'));
  const clients = [];
  t.after(async () => {
    // Keep the original state directories until every actual owner has closed.
    for (const client of clients.toReversed()) await client.close();
    await rm(firstRoot, {recursive: true, force: true});
    await rm(secondRoot, {recursive: true, force: true});
  });
  const first = await connect({mode: 'local', owner: 'local', installation: {directory: firstRoot}});
  clients.push(first);
  const second = await connect({mode: 'local', owner: 'local', installation: {directory: secondRoot}});
  clients.push(second);
  const [firstScope, secondScope] = await Promise.all([
    installedScope(firstRoot), installedScope(secondRoot),
  ]);
  assert.equal(first.profile.scopeRef, firstScope);
  assert.equal(second.profile.scopeRef, secondScope);
  assert.notEqual(first.profile.scopeRef, second.profile.scopeRef);
  const submissionRef = first.newSubmission({nonce: 'same-id'});
  const original = await submit(first, submissionRef);
  const unrelated = await submit(second, second.newSubmission({nonce: 'same-id'}));
  assert.notEqual(original.ref.authorityScopeCid, unrelated.ref.authorityScopeCid);
  assert.equal(original.ref.authorityScopeCid, firstScope);
  assert.equal(unrelated.ref.authorityScopeCid, secondScope);
  await first.close();
  const reopened = await connect({mode: 'local', owner: 'local', installation: {directory: firstRoot}});
  clients.push(reopened);
  assert.equal(reopened.profile.scopeRef, first.profile.scopeRef);
  const lookup = await reopened.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  assert.deepEqual(lookup.admission.ref, original.ref);
  assert.deepEqual((await reopened.attach(lookup.admission.ref)).ref, original.ref);
});

// Actual initial Resource and the ordinary Source completion chain. These
// components never start the fixture's nonexistent Python or submit a Run.
async function completeTableSourceInitialization(f, source, beforeComplete) {
  const composed = composeInstalledSourceEnvironment(f.services, f.moon, f.baseEnvironmentWire,
    source.environmentOriginal ?? source.environmentWire);
  // This is the ordinary late Host policy projection: preserve the published
  // base identity during Source loading, then fund the exact final document.
  const body = {...composed.body, host_policy_profile:{...composed.body.host_policy_profile,
    capacity:{max_graph_construction_edges:1000, max_graph_construction_input_rows:1000,
      max_graph_construction_nodes:1000, ...composed.body.host_policy_profile.capacity}}};
  const wire = canonicalJson({...body, evidence_bundle_cid:contentCid(body)});
  const [numeric, graph] = await Promise.all([
    readFile(new URL('../../spec/contracts/actql-numeric-reduction.json', import.meta.url), 'utf8').then(JSON.parse),
    readFile(new URL('../../spec/dependencies/actql-graph-laws.json', import.meta.url), 'utf8').then(JSON.parse),
  ]);
  const original = readInstalledHostEnvironment(f.services, f.moon, wire,
    {textTime:Object.hasOwn(composed.body.host_policy_profile,'text_time_evaluation'), calendar:false,
      numericProfileCid:contentCid(numeric),graphLawCid:contentCid(graph)});
  assert.equal(original.wire, wire);
  const construct = captureSourceAliasConstruction(installedSourceConfigurationReader(f.services), f.moon);
  const publication = sourceAliasPublication(f.moon, original.admitted, source.queryAliases ?? [], [],
    {construct, installedSources:[source], updateTargets:[], storeTargets:[]});
  const publicationOriginal = sourceAliasPublicationOriginal(f.moon, original.admitted, publication);
  assert.ok(publicationOriginal);
  const inventory = prepareInstalledSourceCheckpointInventory(source, construct);
  assert.equal(inventory.sources.length, 129);
  beforeComplete?.();
  completeInstalledSourceInitialization(f.services, f.sourceInputOriginal,
    publicationOriginal.preparedEnvironment, original.wire, original);
  return {original, inventory};
}

function constructionBudgetRefusal(failure) {
  const pending = [failure], seen = new Set();
  while (pending.length && seen.size < 12) {
    const value = pending.shift();
    if (!value || typeof value !== 'object' || seen.has(value)) continue;
    seen.add(value);
    if (value.installedSourcePhase === 'ReserveInstalledSourceConstruction' &&
        value.installedSourceIssueTag === 7 &&
        (BigInt(value.installedSourceRetainedBytes) > 536870912n ||
          BigInt(value.installedSourceExecutionBytes) > 536870912n)) return true;
    pending.push(value.primaryFailure, value.cause);
  }
  return false;
}

test('Table129 final Source initialization retains its nominal original under default512MiB', async t => {
  const f = await boundConstructionActualFixture(t);
  const limits = f.moon.clientLocalPreparationResourceLimits(f.moon.clientLocalResourcePolicyOriginal());
  assert.equal(limits[4], 536870912n); assert.equal(limits[5], 536870912n);
  const selected = await f.tableSourceProfile({targetCount:129});
  const source = await f.load(selected);
  assert.deepEqual(source.tableReadTargets.map(target => target.resource),
    Array.from({length:129}, (_, index) => `rows_${index}`));
  for (const [index, target] of source.tableReadTargets.entries()) {
    assert.deepEqual(target.selector, selected.value.targets[index].selector);
  }
  const {original, inventory} = await completeTableSourceInitialization(f, source);
  assert.equal(inventory.bindings.length, 129);
  assert.equal(original.wire, canonicalJson({...original.body, evidence_bundle_cid:original.evidenceCid}));
  assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});

test('Table129 Source initialization refuses genuine coheld input demand without another budget', async t => {
  const f = await boundConstructionActualFixture(t);
  const path = join(f.root, 'retained-original-metadata.txt'), input = 'A'.repeat(4 * 1024 * 1024);
  await writeFile(path, input);
  const held = await installedSourceConfigurationReader(f.services).readText(path, {maxBytes:input.length});
  assert.equal(held.length, input.length);
  const selected = await f.tableSourceProfile({targetCount:129});
  await assert.rejects(f.load(selected), constructionBudgetRefusal);
  assert.equal(f.sources.length, 0); assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});

test('Table129 Source completion rejects original current loss before adopting the body', async t => {
  const f = await boundConstructionActualFixture(t);
  const source = await f.load(await f.tableSourceProfile({targetCount:129}));
  let fault;
  await assert.rejects(completeTableSourceInitialization(f, source,
    () => {fault=f.failCurrentBeforeNextConstruction();}));
  assert.equal(fault.calls, 1); assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});
