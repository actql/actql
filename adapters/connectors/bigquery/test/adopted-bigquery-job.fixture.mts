import {declaredSourceFixtureEnvironment, combineSourceFixtureEnvironments} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {observeRecordApprovalDescriptors} from '../../../../scripts/fixtures/record-approval/scoped-fds.fixture.mjs';
import {fields, jobBody, metadataBody, resultBody, statement} from './bigquery-provider-data.fixture.mjs';
import declarations from './bigquery-read-declaration.fixture.json' with {type: 'json'};

const consumer = process.env.ACTQL_TEST_BIGQUERY_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const local = new URL('.', pathToFileURL(createRequire(join(consumer, 'package.json')).resolve('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(createRequire(join(consumer, 'package.json')).resolve('@actql/node')).href);
const runtime = dirname(dirname(binary));
const [nativeArtifact, sdkArtifact] = await Promise.all([
  readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
  readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
]);
assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
const connection = 'bigquery:bigquery';
const resource = 'usage_30d';
const target = {connectorId: 'bigquery', resource, project: 'acme-project', dataset: 'product', table: 'usage', location: 'EU'};
const peer = {...target, connectorId: 'bigquery-peer', resource: 'usage_peer', table: 'usage_peer'};
const peerStatement = statement.replace('`usage`', '`usage_peer`');
type FixtureCase = 'success' | 'filtered' | 'submit-refused' | 'submit-lost' | 'status-refused' | 'sibling' |
  'malformed-metadata' | 'invalid-table-schema' | 'row-limit-first' | 'row-limit-split' |
  'row-limit-second' | 'response-limit' | 'response-disconnected' | 'total-mismatch' | 'foreign-page';
const token = 'bigquery-fixture-secret';
const sql = 'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM bigquery.usage_30d WHERE TRUE |> RESULT records';
const filteredSql = sql.replace('WHERE TRUE', 'WHERE ACTIVE_USERS < 0');
const filteredStatement = statement + ' WHERE `ACTIVE_USERS` < 0';
const paths = '/bigquery/v2/projects/acme-project';
const peerSql = sql.replace('bigquery.usage_30d', 'bigquery_peer.usage_peer');
const selectedFields = Object.freeze([fields[0]!,
  {name: 'ACTIVE_USERS', type: 'INT64', mode: 'REQUIRED'}, fields[2]!]);
const expected = [
  {ACCOUNT_ID: 'a1', ACTIVE_USERS: '-9223372036854775808', TREND: 'down'},
  {ACCOUNT_ID: 'a2', ACTIVE_USERS: '9223372036854775807', TREND: null},
];
const invoke = promisify(execFile);

async function environment(withPeer: boolean) {
  const base = (await readFile(new URL('spec/local-check-environment.json', local), 'utf8')).trimEnd();
  const original = declaredSourceFixtureEnvironment(base, declarations.selected).wire;
  if (!withPeer) return original;
  const sibling = declaredSourceFixtureEnvironment(base, declarations.peer).wire;
  return combineSourceFixtureEnvironments(base, original, sibling);
}

async function adopt(t: TestContext, scenario: FixtureCase = 'success', store = false) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'adopted-bigquery-', label: 'Adopted BigQuery Job'});
  const jobs = new Map<string, string>();
  const limited = scenario.startsWith('row-limit-');
  const pageSize = scenario === 'row-limit-second' ? 4 : limited ? 8 : 2;
  const selectedRows = limited
    ? Array.from({length: scenario === 'row-limit-second' ? 8 : 9}, (_, i) => ({
      ...expected[0]!, ACCOUNT_ID: `a${i + 1}`,
    }))
    : scenario === 'filtered' ? expected.slice(0, 1) : expected;
  const firstPageSize = scenario === 'total-mismatch' ? 1 : scenario === 'row-limit-second' ? 3
    : scenario === 'row-limit-split' ? 8 : selectedRows.length;
  const requestedJob = (pathname: string, route: 'jobs' | 'queries') => {
    const id = pathname.slice(paths.length + route.length + 2);
    const query = jobs.get(id);
    assert.equal(pathname, paths + '/' + route + '/' + id);
    assert(query, 'expected the provider to receive this Job reference in its original POST');
    return {id, query};
  };
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: 'Bearer ' + token},
    faults: scenario === 'submit-refused' ? [{kind: 'reply', method: 'POST', pathname: paths + '/jobs',
      reply: {status: 429, headers: {'retry-after': '0'}}}]
      : scenario === 'submit-lost' ? [{kind: 'apply-then-lose-reply', method: 'POST', pathname: paths + '/jobs'}]
      : [],
    routes: [
      {method: 'POST', pathname: paths + '/jobs', handle(request) {
        assert.equal(request.headers['content-type'], 'application/json');
        assert.equal(request.headers['user-agent'], 'actql-bigquery/0.1');
        const submitted = JSON.parse(request.body);
        const {jobId} = submitted.jobReference;
        assert.match(jobId, /^actql_[0-9a-f]{64}$/u);
        assert.equal(jobs.has(jobId), false, 'the provider received a repeated Job POST');
        assert.deepEqual(submitted.jobReference, {jobId, location: 'EU', projectId: 'acme-project'});
        const query = submitted.configuration.query.query;
        const statements = scenario === 'filtered' ? [filteredStatement]
          : scenario === 'sibling' ? [statement, peerStatement] : [statement];
        assert(statements.includes(query), query);
        assert.deepEqual(submitted.configuration.query, {
          maximumBytesBilled: '1000000', query, useLegacySql: false,
        });
        jobs.set(jobId, query);
        if (scenario === 'sibling' && query === statement) return {status: 429, body: {rateLimited: true}};
        return {body: jobBody(jobId, {state: 'RUNNING', query}).toString('utf8')};
      }},
      {method: 'GET', pathname: /\/jobs\/actql_[0-9a-f]{64}$/u, handle(request) {
        const {id, query} = requestedJob(request.pathname, 'jobs');
        assert.deepEqual(request.query, {location: 'EU'});
        if (scenario === 'status-refused') return {status: 403, body: {denied: true}};
        return {body: jobBody(id, {query}).toString('utf8')};
      }},
      {method: 'GET', pathname: /\/queries\/actql_[0-9a-f]{64}$/u, handle(request) {
        const {id} = requestedJob(request.pathname, 'queries');
        const second = request.query.pageToken === 'second';
        assert.deepEqual(request.query, {location: 'EU', maxResults: String(pageSize), timeoutMs: '0',
          ...(second ? {pageToken: 'second'} : {})});
        if (scenario === 'response-limit') return {body: 'x'.repeat(8192)};
        const page = second ? selectedRows.slice(firstPageSize) : selectedRows.slice(0, firstPageSize);
        const next = !second && firstPageSize < selectedRows.length ? 'second' : undefined;
        const observedId = scenario === 'foreign-page'
          ? id.slice(0, -1) + (id.endsWith('f') ? 'e' : 'f') : id;
        return {body: resultBody(observedId, {selectedFields,
          total: String(scenario === 'total-mismatch' && second ? 1 : selectedRows.length), token: next,
          rows: page.map(value => [value.ACCOUNT_ID, value.ACTIVE_USERS, value.TREND])}).toString('utf8'),
          ...(scenario === 'response-disconnected' ? {disconnectAfterBytes: 30} : {})};
      }},
    ],
  });
  const directory = join(scratch.path, 'host'), configuration = join(directory, 'source');
  const env = await environment(scenario === 'sibling');
  const snapshots = JSON.parse(env).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[];
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  await writeFile(credentialPrivateKeyPath, generateKeyPairSync('ed25519').privateKey.export(
    {format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'});
  await writeFile(credentialSecretPath, token, {mode: 0o600, flag: 'wx'});
  const profileFor = (original: typeof target, alias: string, metadataFile: string, siteFile: string) => {
    const view = snapshots.find(item => item.source_ref ===
      'connector://' + original.connectorId + '/' + original.resource + '#records');
    assert(view);
    return {
      version: 'actql-installed-bigquery-source/0.1', ...original,
      metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
      accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
        account_id: 'fixture', entries: [{...residentSourceFixturePermission('table-read', original.resource, 'read'),
          principal: {any_of: ['operator']}, connection: {any_of: ['bigquery:' + original.connectorId]}}]}),
      queryAliases: [{name: alias, sourceRef: view.source_ref,
        sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid}],
      limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 32768,
        maxNodes: 1000, maxDepth: 16, maxFields: 16, maxNameBytes: 4096, maxSchemaBytes: 4096,
        maxRows: limited ? 8 : 2, maxResults: pageSize, maxValueNodes: 1000, maxValueTextBytes: 4096,
        maxCursorBytes: 256, maxIdentityBytes: 1024, maxTargetBytes: 8192, maxRouteComponentBytes: 1024,
        maxRowsWireBytes: 65536, maxRowsWireNodes: 4096, maxRowsWireDepth: 16, maxRequestBytes: 8192,
        maxPages: 4, maxRequests: 8, perPage: pageSize, timeoutMs: 0, maxSecretBytes: 1024, pollDelayMs: 0,
        maximumBytesBilled: '1000000', maxDeclarationBytes: 200000, maxDeclarationNodes: 20000, maxCaBytes: 8192},
    };
  };
  const siteFor = (name: string) => ({
    version: 'actql-installed-bigquery-site/0.1', apiOrigin: provider.origin,
    credentialAuthorityId: name, credentialKeyId: 'key', credentialPrivateKeyPath,
    credentialSecretPath, caPath: provider.caPath, environment: 'test',
    journalRoot: join(scratch.path, name + '-journal'), namespaceId: name,
    siteGeneration: 1, siteKey: name,
  });
  const metadata = (selected: typeof target) => {
    const original = metadataBody(selectedFields, selected.table).toString('base64');
    const body = scenario === 'malformed-metadata' ? original + '\n'
      : scenario === 'invalid-table-schema' ? Buffer.from('{}', 'utf8').toString('base64') : original;
    return JSON.stringify({version: 'actql-bigquery-read-metadata/0.1', ...selected, apiOrigin: provider.origin, body});
  };
  const metadataFile = 'bigquery-metadata.json', siteFile = 'bigquery-site.json';
  const selectedConfiguration: Record<string, string> = {[metadataFile]: metadata(target)};
  const additionalSources = scenario !== 'sibling' ? [] : [{
    profile: profileFor(peer, 'bigquery_peer.usage_peer', 'bigquery-peer-metadata.json', 'bigquery-peer-site.json'),
    site: siteFor('bigquery-peer'), siteFile: 'bigquery-peer-site.json',
    sourceConnection: 'bigquery:' + peer.connectorId, resources: [peer.resource],
  }];
  if (scenario === 'sibling') selectedConfiguration['bigquery-peer-metadata.json'] = metadata(peer);
  const destination = join(directory, 'destination');
  const adoptionEnvironment = {...process.env, HOME: join(scratch.path, 'operator')};
  if (store) {
    const operator = join(adoptionEnvironment.HOME, '.config', 'actql');
    await mkdir(operator, {recursive: true, mode: 0o700});
    await writeFile(join(operator, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  }
  await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment: env,
    profile: profileFor(target, 'bigquery.usage_30d', metadataFile, siteFile), siteFile, site: siteFor('bigquery-fixture'),
    realization: 'row-source-acquired', sourceConnection: connection, resources: [resource], results: ['records'],
    selectedConfiguration, additionalSources, sourceInOperatorConfig: true,
    ...(store ? {adoptionEnvironment, initializeSigning: true, prepareOperator: async (source: string) => {
      const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
      const config = await read('config.json');
      const account = await read('account.json');
      config.native.local.initial_host_signing = {
        principal: 'operator', connection: 'cli', resource: 'key/initial-host-attestation',
      };
      config.native.local.effect_review_readers = ['operator'];
      config.native.local.installation_files.push('actql.config.json', 'connectors.json', 'host.json');
      config.native.local.installation_files.sort();
      account.entries.push(
        residentSourceFixturePermission('effect-host-attestation', 'key/initial-host-attestation', 'sign'),
        residentSourceFixturePermission('effect-owner-resolve', 'run', 'resolve'),
        {...residentSourceFixturePermission('effect-destination', 'files', ['effect', 'files.write', 'read']),
          connection: {any_of: ['destination']}},
      );
      account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
      await mkdir(destination, {mode: 0o700});
      await Promise.all(Object.entries({
        'config.json': config, 'account.json': account, 'host.json': {version: 'actql-host/0.1'},
        'actql.config.json': {version: 'actql-config/0.1', connectors: 'connectors.json'},
        'connectors.json': {version: 'actql-connectors/0.1', connections: {
          destination: {connector: 'local', root: '../destination'},
        }},
      }).map(([name, body]) => writeFile(join(source, name), canonicalJson(body))));
    }} : {})});
  assert.deepEqual(provider.seen(), []);
  const calls = () => provider.seen().map(request => request.method);
  return {directory, destination, provider, scratch, calls, jobs,
    env: store ? adoptionEnvironment : process.env, submission: join(scratch.path, 'submission.json')};
}

function child(fixture: Awaited<ReturnType<typeof adopt>>, action: string, source = sql) {
  return invoke(process.execPath, [fileURLToPath(new URL('./adopted-bigquery-job.child.mjs', import.meta.url)),
    fixture.directory, consumer!, fixture.submission, action, source], {env: fixture.env, timeout: 30_000});
}

for (const phase of ['entered', 'accepted'] as const) {
  test(`adopted BigQuery keeps its original Submission after the ${phase} COMMIT`, async t => {
    const fixture = await adopt(t);
    await assert.rejects(child(fixture, phase), {code: 77});
    const expectedSends = phase === 'entered' ? [] : ['POST'];
    const methods = () => fixture.provider.seen().map(request => request.method);
    assert.deepEqual(methods(), expectedSends);
    let originalRef: unknown;
    for (let repeat = 0; repeat < 2; repeat++) {
      const observed = JSON.parse((await child(fixture, 'replay')).stdout) as {pid: number; ref: unknown};
      assert.notEqual(observed.pid, process.pid);
      if (repeat === 0) originalRef = observed.ref;
      else assert.deepEqual(observed.ref, originalRef);
      assert.deepEqual(methods(), expectedSends);
    }
    fixture.scratch.passed();
  });
}

for (const scenario of ['success', 'submit-refused', 'filtered'] as const) {
  const refusal = scenario === 'submit-refused';
  const source = scenario === 'filtered' ? filteredSql : sql;
  const rows = scenario === 'filtered' ? expected.slice(0, 1) : expected;
  const behavior = scenario === 'filtered' ? 'sends the checked WHERE and retains those rows'
    : refusal ? 'preserves the provider HTTP refusal' : 'publishes the original Job rows';
  test(`adopted BigQuery ${behavior} across processes`, async t => {
    const fixture = await adopt(t, scenario);
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}});
    const signal = AbortSignal.timeout(30_000);
    const submissionRef = client.newSubmission({nonce: 'bigquery-original-run'});
    const sends = refusal ? ['POST'] : ['POST', 'GET', 'GET'];
    let original;
    try {
      await writeFile(fixture.submission, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      const run = await client.startSource(source, {format: 'sql', submissionRef, signal});
      original = run.ref;
      const state = await run.wait({until: 'terminal', signal});
      assert.equal(state.status, refusal ? 'failed' : 'succeeded', JSON.stringify(state));
      assert.equal(state.control?.physical_stop, 'confirmed');
      if (refusal) {
        assert.equal(state.result_available, false);
        assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
        await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
      } else {
        assert.deepEqual(JSON.parse(JSON.stringify(await run.result('records').all({signal}),
          (_, value) => typeof value === 'bigint' ? value.toString() : value)), rows);
      }
    } finally {
      await client.close();
    }
    assert.deepEqual(fixture.provider.seen().map(request => request.method), sends);
    const [first, last] = (await child(fixture, refusal ? 'refusal' : 'success', source)).stdout.trim().split('\n').map(line => JSON.parse(line));
    if (!refusal) {
      assert.deepEqual(first.rows, rows);
      const description = JSON.parse((await child(fixture, 'describe', source)).stdout);
      assert.notEqual(description.pid, process.pid);
      assert.deepEqual(description.ref, original);
    }
    const cold = last ?? first;
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, original);
    assert.deepEqual(fixture.provider.seen().map(request => request.method), sends);
    fixture.scratch.passed();
  });
}

const completionRefusals = [
  ['row-limit-first', 'ACTQL_E_SOURCE_ROW_LIMIT'],
  ['row-limit-split', 'ACTQL_E_SOURCE_ROW_LIMIT'],
  ['row-limit-second', 'ACTQL_E_SOURCE_ROW_LIMIT'],
  ['response-limit', 'ACTQL_E_EXECUTION_LIMIT'],
  ['response-disconnected', 'ACTQL_E_SOURCE_READ_UNAVAILABLE'],
  ['total-mismatch', 'ACTQL_E_SOURCE_INVALID_RESPONSE'],
] as const;

for (const [scenario, code] of completionRefusals) {
  test(`adopted BigQuery ${scenario} saves a stopped Run after the original Job completes`, async t => {
    const fixture = await adopt(t, scenario);
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}});
    const signal = AbortSignal.timeout(30_000);
    const submissionRef = client.newSubmission({nonce: 'bigquery-' + scenario});
    let reference;
    let state;
    try {
      await writeFile(fixture.submission, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      const run = await client.startSource(sql, {format: 'sql', submissionRef, signal});
      reference = run.ref;
      state = await run.wait({until: 'terminal', signal});
      assert.equal(state.status, 'failed');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.terminal_error?.code, code, JSON.stringify(state));
      if (code === 'ACTQL_E_EXECUTION_LIMIT') {
        assert.equal(state.terminal_error?.message, 'Source read exceeded its response capacity');
      }
      if (code === 'ACTQL_E_SOURCE_ROW_LIMIT') {
        assert.equal(state.terminal_error?.message, 'Source read exceeded its row limit');
      }
      assert.equal(state.result_available, false);
      await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
    } finally {
      await client.close();
    }
    const requests = fixture.provider.seen().map(({method, pathname, query}) => ({method, pathname, query}));
    const secondPage = scenario === 'row-limit-second' || scenario === 'total-mismatch';
    assert.deepEqual(requests.map(request => request.method),
      secondPage ? ['POST', 'GET', 'GET', 'GET'] : ['POST', 'GET', 'GET']);
    assert.deepEqual(requests.filter(request => request.pathname.includes('/queries/')).map(request => request.query.pageToken),
      secondPage ? [undefined, 'second'] : [undefined]);
    const cold = JSON.parse((await child(fixture, 'completed-refusal')).stdout);
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, reference);
    assert.equal(cold.status.run_id, state.run_id);
    assert.equal(cold.status.revision, state.revision);
    assert.deepEqual(cold.status.terminal_error, state.terminal_error);
    const afterRead = fixture.provider.seen().map(({method, pathname, query}) => ({method, pathname, query}));
    assert.deepEqual(afterRead, requests);
    t.diagnostic(JSON.stringify({code, parentPid: process.pid, coldPid: cold.pid, runId: state.run_id,
      revision: state.revision, physicalStop: state.control?.physical_stop,
      methods: requests.map(request => request.method), coldAdditionalRequests: afterRead.length - requests.length}));
    fixture.scratch.passed();
  });
}

const unresolvedCases = [
  ['status-refused', 'a refused BigQuery observation keeps the accepted Job unresolved across processes'],
  ['submit-lost', 'a lost BigQuery submit reply keeps the original attempt unresolved across processes'],
  ['foreign-page', 'a foreign BigQuery result page keeps the accepted Job unresolved across processes'],
  ['submit-lost', 'a lost BigQuery submit reply with STORE keeps the original attempt unresolved across processes', true],
] as const;

for (const [scenario, name, store = false] of unresolvedCases) {
  test(name, async t => {
    const fixture = await adopt(t, scenario, store);
    const source = store ? sql.replace(' |> RESULT records',
      " |> SERIALIZE FORMAT JSONL ORDER BY ACCOUNT_ID OPTIONS (name = 'lost.jsonl', max_rows = 2, max_bytes = 512)" +
      ' |> RESULT records |> EFFECT STORE destination.files SET (path = name, content = content)') : sql;
    const sends = scenario === 'foreign-page' ? ['POST', 'GET', 'GET']
      : scenario === 'status-refused' ? ['POST', 'GET'] : ['POST'];
    type Observation = {pid: number; ref: unknown; status: {run_id: string; control: {physical_stop: string}}};
    const submitted = JSON.parse((await child(fixture, 'submit-unresolved', source)).stdout) as Observation;
    assert.notEqual(submitted.pid, process.pid);
    assert.deepEqual(fixture.calls(), sends);
    assert.deepEqual([...fixture.jobs.values()], [statement]);
    const cold = JSON.parse((await child(fixture, 'replay', source)).stdout) as Observation;
    assert.notEqual(cold.pid, submitted.pid);
    assert.deepEqual(cold.ref, submitted.ref);
    assert.equal(cold.status.run_id, submitted.status.run_id);
    assert.deepEqual(fixture.calls(), sends);
    if (store) assert.deepEqual(await readdir(fixture.destination), []);
    t.diagnostic(JSON.stringify({runId: cold.status.run_id, methods: sends, submitPid: submitted.pid, coldPid: cold.pid,
      physicalStop: cold.status.control.physical_stop, coldAdditionalRequests: fixture.calls().length - sends.length}));
    fixture.scratch.passed();
  });
}

test('a refused first BigQuery Job leaves another adopted Source usable on the same Host', async t => {
  const fixture = await adopt(t, 'sibling');
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: fixture.directory}});
  let original;
  try {
    const failedSignal = AbortSignal.timeout(30_000);
    const rejected = await client.startSource(sql, {format: 'sql', signal: failedSignal,
      submissionRef: client.newSubmission({nonce: 'bigquery-refused-source'})});
    const refusal = await rejected.wait({until: 'terminal', signal: failedSignal});
    assert.equal(refusal.status, 'failed');
    assert.equal(refusal.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
    assert.equal(refusal.control?.physical_stop, 'confirmed');
    await assert.rejects(rejected.result('records').all({signal: failedSignal}), {code: 'ResultUnavailable'});
    assert.deepEqual(fixture.calls(), ['POST']);

    const signal = AbortSignal.timeout(30_000);
    const submissionRef = client.newSubmission({nonce: 'bigquery-surviving-source'});
    await writeFile(fixture.submission, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
    const run = await client.startSource(peerSql, {format: 'sql', submissionRef, signal});
    original = run.ref;
    assert.notDeepEqual(original, rejected.ref);
    assert.equal((await run.wait({until: 'terminal', signal})).status, 'succeeded');
    const result = run.result('records');
    assert.deepEqual(JSON.parse(JSON.stringify(await result.all({signal}),
      (_, value) => typeof value === 'bigint' ? value.toString() : value)), expected);
    assert.deepEqual([...fixture.jobs.values()], [statement, peerStatement]);
    assert.deepEqual(fixture.calls(), ['POST', 'POST', 'GET', 'GET']);
  } finally {
    await client.close();
  }
  const [data, observation] = (await child(fixture, 'success', peerSql)).stdout.trim().split('\n')
    .map(line => JSON.parse(line));
  assert.deepEqual(data.rows, expected);
  assert.notEqual(observation.pid, process.pid);
  assert.deepEqual(observation.ref, original);
  assert.deepEqual(fixture.calls(), ['POST', 'POST', 'GET', 'GET']);
  fixture.scratch.passed();
});

for (const scenario of ['malformed-metadata', 'invalid-table-schema'] as const) {
  test(`adopted BigQuery refuses ${scenario} before opening a Run or sending`, async t => {
    const fixture = await adopt(t, scenario);
    await assert.rejects(connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}}), {code: 'InvalidInstalledSourceProfile'});
    assert.deepEqual(fixture.calls(), []);
    if (process.platform === 'linux' || process.platform === 'darwin') {
      assert.deepEqual((await observeRecordApprovalDescriptors([fixture.scratch.path])).openPaths, []);
    }
    fixture.scratch.passed();
  });
}
