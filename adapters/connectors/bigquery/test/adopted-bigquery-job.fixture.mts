import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {observeRecordApprovalDescriptors} from '../../../../scripts/fixtures/record-approval/scoped-fds.fixture.mjs';
import {fields, jobBody, metadataBody, resultBody, statement} from './bigquery-provider-data.fixture.mjs';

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
type FixtureCase = 'success' | 'submit-refused' | 'submit-lost' | 'status-refused' | 'sibling' |
  'malformed-metadata' | 'invalid-table-schema';
const token = 'bigquery-fixture-secret';
const sql = 'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM bigquery.usage_30d WHERE TRUE |> RESULT records';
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
  const [moon, publication, runtimeResult, base]: [
    typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    typeof import('../../../host-node/installed-row-source-environment.mjs'),
    typeof import('../../../host-common/runtime-result.mjs'), string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    import(new URL('adapters/host-common/runtime-result.mjs', local).href),
    readFile(new URL('spec/local-check-environment.json', local), 'utf8'),
  ]);
  const schema = canonicalJson({
    ACCOUNT_ID: {type: 'string', nullable: false},
    ACTIVE_USERS: {type: 'int64', nullable: false},
    TREND: {type: 'string', nullable: true},
  });
  const declaration = (selected: typeof target) => {
    const original = runtimeResult.checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
      selected.connectorId, 'bigquery', 'bigquery/0.1', JSON.stringify({views: [{
        resource: selected.resource, resource_kind: 'relation', schema_wire: schema,
        schema_cid: 'sha256:' + createHash('sha256').update(schema).digest('hex'),
      }]}), undefined));
    return publication.rowSourceCheckEnvironment(base.trimEnd(),
      JSON.parse(moon.clientProgramRowSourceDeclarationJson(original))).wire;
  };
  const original = declaration(target);
  if (!withPeer) return original;
  const {composeInstalledCheckEnvironment}: typeof import('../../../host-node/installed-check-environment.mjs') =
    await import(new URL('adapters/host-node/installed-check-environment.mjs', local).href);
  return composeInstalledCheckEnvironment(moon, base.trimEnd(), original, declaration(peer));
}

async function adopt(t: TestContext, scenario: FixtureCase = 'success') {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'adopted-bigquery-', label: 'Adopted BigQuery Job'});
  const jobs = new Map<string, string>();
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
        assert([statement, ...(scenario === 'sibling' ? [peerStatement] : [])].includes(query));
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
        assert.deepEqual(request.query, {location: 'EU', maxResults: '2', timeoutMs: '0'});
        return {body: resultBody(id, {selectedFields, rows: expected.map(value => [
          value.ACCOUNT_ID, value.ACTIVE_USERS, value.TREND,
        ])}).toString('utf8')};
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
        maxRows: 2, maxResults: 2, maxValueNodes: 1000, maxValueTextBytes: 4096,
        maxCursorBytes: 256, maxIdentityBytes: 1024, maxTargetBytes: 8192, maxRouteComponentBytes: 1024,
        maxRowsWireBytes: 65536, maxRowsWireNodes: 4096, maxRowsWireDepth: 16, maxRequestBytes: 8192,
        maxPages: 4, maxRequests: 8, perPage: 2, timeoutMs: 0, maxSecretBytes: 1024, pollDelayMs: 0,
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
  await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment: env,
    profile: profileFor(target, 'bigquery.usage_30d', metadataFile, siteFile), siteFile, site: siteFor('bigquery-fixture'),
    realization: 'row-source-acquired', sourceConnection: connection, resources: [resource], results: ['records'],
    selectedConfiguration, additionalSources, sourceInOperatorConfig: true});
  assert.deepEqual(provider.seen(), []);
  const calls = () => provider.seen().map(request => request.method);
  return {directory, provider, scratch, calls, jobs,
    submission: join(scratch.path, 'submission.json')};
}

function child(fixture: Awaited<ReturnType<typeof adopt>>, action: string, source = sql) {
  return invoke(process.execPath, [fileURLToPath(new URL('./adopted-bigquery-job.child.mjs', import.meta.url)),
    fixture.directory, consumer!, fixture.submission, action, source], {timeout: 30_000});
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

for (const refusal of [false, true]) {
  test(`adopted BigQuery ${refusal ? 'preserves the provider HTTP refusal' : 'publishes the original Job rows'} across processes`, async t => {
    const fixture = await adopt(t, refusal ? 'submit-refused' : 'success');
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}});
    const signal = AbortSignal.timeout(30_000);
    const submissionRef = client.newSubmission({nonce: 'bigquery-original-run'});
    const sends = refusal ? ['POST'] : ['POST', 'GET', 'GET'];
    let original;
    try {
      await writeFile(fixture.submission, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      const run = await client.startSource(sql, {format: 'sql', submissionRef, signal});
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
          (_, value) => typeof value === 'bigint' ? value.toString() : value)), expected);
      }
    } finally {
      await client.close();
    }
    assert.deepEqual(fixture.provider.seen().map(request => request.method), sends);
    const [first, last] = (await child(fixture, refusal ? 'refusal' : 'success')).stdout.trim().split('\n').map(line => JSON.parse(line));
    if (!refusal) {
      assert.deepEqual(first.rows, expected);
      const description = JSON.parse((await child(fixture, 'describe')).stdout);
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

for (const scenario of ['status-refused', 'submit-lost'] as const) {
  test(scenario === 'status-refused'
    ? 'a refused BigQuery observation keeps the accepted Job unresolved across processes'
    : 'a lost BigQuery submit reply keeps the original attempt unresolved across processes', async t => {
    const fixture = await adopt(t, scenario);
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}});
    const signal = AbortSignal.timeout(30_000);
    const submissionRef = client.newSubmission({nonce: 'bigquery-' + scenario});
    const sends = scenario === 'status-refused' ? ['POST', 'GET'] : ['POST'];
    let original;
    try {
      await writeFile(fixture.submission, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      try {
        original = (await client.startSource(sql, {format: 'sql', submissionRef, signal})).ref;
      } catch (issue) {
        assert.equal((issue as {code?: string}).code, 'SubmissionUnknown');
        const admitted = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(admitted.kind, 'ready');
        original = admitted.admission.ref;
      }
      const run = await client.attach(original);
      const state = await run.status({signal});
      assert.equal(state.status, 'running', JSON.stringify(state));
      assert.equal(state.control?.physical_stop, 'unknown');
      assert.equal(state.result_available, false);
      const reconciled = await run.reconcile({signal});
      assert.equal(reconciled.status, 'needs_reconciliation');
      assert.equal(reconciled.run_id, state.run_id);
      assert.equal(reconciled.control?.physical_stop, 'unknown');
      assert.equal(reconciled.result_available, false);
      await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
      assert.deepEqual(fixture.calls(), sends);
      assert.deepEqual([...fixture.jobs.values()], [statement]);
    } finally {
      await client.close();
    }
    const cold = JSON.parse((await child(fixture, 'replay')).stdout) as {pid: number; ref: unknown};
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, original);
    assert.deepEqual(fixture.calls(), sends);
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
