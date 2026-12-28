import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {pathToFileURL} from 'node:url';
import {openHttpsExchangeFixture} from '../../adapters/site-node/https-exchange-fixture.mjs';
import {metadataBody as bigQueryMetadata, jobBody, resultBody as bigQueryResults}
  from '../../adapters/connectors/bigquery/test/bigquery-provider-data.fixture.mjs';
import {metadataBody as snowflakeMetadata, pending, resultBody as snowflakeResults}
  from '../../adapters/connectors/snowflake/test/snowflake-response.fixture.mjs';
import bigQueryOriginal from '../../adapters/connectors/bigquery/test/bigquery-read-declaration.fixture.json' with {type: 'json'};
import snowflakeOriginal from '../../adapters/connectors/snowflake/test/snowflake-read-declaration.fixture.json' with {type: 'json'};
import keyed from './warehouse-original-key-declarations.fixture.json' with {type: 'json'};
import {createOwnedScratch} from '../owned-scratch.mjs';
import {residentSourceFixturePermission} from '../test-native-local-source-result.mjs';
import {canonicalJson} from './configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';
import {adoptHttpsSiteForTest} from './native-https-site-adoption.mjs';

const selectedProvider = process.env.ACTQL_TEST_ORDERED_WAREHOUSE;
assert(selectedProvider === 'bigquery' || selectedProvider === 'snowflake');
const providerName = selectedProvider;
const bigQuery = providerName === 'bigquery';
const consumer = process.env.ACTQL_TEST_WAREHOUSE_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const resolve = createRequire(join(consumer, 'package.json')).resolve;
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolve('@actql/node')).href);
const local = new URL('.', pathToFileURL(resolve('@actql/local-node')));
const runtime = dirname(dirname(binary));
const [native, node] = await Promise.all([
  readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
  readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
]);
assert.equal(native.sourceSha, node.sourceSha);
assert.equal(native.localRuntime.sha256, node.localRuntime.sha256);
if (process.env.GITHUB_SHA) assert.equal(native.sourceSha, process.env.GITHUB_SHA);

type Row = readonly [string, string, string | null];
type SourceKey = 'keyless' | 'single' | 'composite';
type Scenario = Readonly<{
  name: string;
  key: SourceKey;
  rows: readonly Row[];
  hostOrder?: true;
  paged?: true;
  expectedPages: readonly number[];
  expected: readonly Row[] | 'duplicate';
}>;
const resource = 'usage_30d';
const columns = ['ACCOUNT_ID', 'ACTIVE_USERS', 'TREND'];
const target = bigQuery
  ? {connectorId: providerName, resource, project: 'acme-project', dataset: 'product', table: 'usage', location: 'EU'}
  : {connectorId: providerName, resource, database: 'PRODUCT', schema: 'USAGE', table: 'USAGE_30D'};
const sql = bigQuery
  ? 'SELECT `ACCOUNT_ID`, `ACTIVE_USERS`, `TREND` FROM `acme-project`.`product`.`usage`'
  : 'SELECT "ACCOUNT_ID","ACTIVE_USERS","TREND" FROM "PRODUCT"."USAGE"."USAGE_30D"';
const remotePredicate = bigQuery ? " WHERE `ACCOUNT_ID` = 'a1'" : " WHERE \"ACCOUNT_ID\" = 'a1'";
const fields = [
  {name: 'ACCOUNT_ID', type: 'STRING', mode: 'REQUIRED'},
  {name: 'ACTIVE_USERS', type: 'INT64', mode: 'REQUIRED'},
  {name: 'TREND', type: 'STRING', mode: 'NULLABLE'},
];
const maskedDuplicates: readonly Row[] = [['a1', '2', 'visible'], ['a2', '4', 'hidden-1'], ['a2', '7', 'hidden-2']];
const cases: readonly Scenario[] = [
  {name: 'keyless original WHERE delegates', key: 'keyless', rows: maskedDuplicates,
    expectedPages: [1], expected: [maskedDuplicates[0]]},
  {name: 'keyed original WHERE excludes duplicates outside the predicate', key: 'single',
    rows: maskedDuplicates, expectedPages: [1], expected: [maskedDuplicates[0]]},
  {name: 'keyed original WHERE refuses duplicates inside the predicate', key: 'single',
    rows: [['a1', '2', 'visible-1'], ['a2', '4', 'hidden'], ['a1', '7', 'visible-2']],
    expectedPages: [2], expected: 'duplicate'},
  {name: 'Host rejects the same key on different pages', key: 'single', hostOrder: true, paged: true,
    rows: [['a1', '2', 'first page'], ['a2', '4', 'other row'], ['a1', '7', 'second page']],
    expectedPages: [2, 1], expected: 'duplicate'},
  {name: 'Host breaks ties by the complete compound key across pages', key: 'composite', hostOrder: true, paged: true,
    rows: [['a1', '9', 'later'], ['a2', '0', 'last'], ['a1', '2', 'first']],
    expectedPages: [2, 1], expected: [['a1', '2', 'first'], ['a1', '9', 'later'], ['a2', '0', 'last']]},
];

async function fixture(t: TestContext, scenario: Scenario) {
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: providerName + '-original-key-', label: 'Original warehouse key validation'});
  const directory = join(scratch.path, 'host'), configuration = join(directory, 'source');
  const metadataFile = providerName + '-metadata.json', siteFile = providerName + '-site.json';
  const token = 'local-original-warehouse-key';
  const paths = '/bigquery/v2/projects/acme-project';
  const handle = 'original-key-statement';
  const tokenEnvironment = 'ACTQL_TEST_ORIGINAL_SNOWFLAKE_TOKEN';
  const cursor = 'next-original-key-page';
  let submitted: {statement: string; identity: string; rows: readonly Row[]} | undefined;
  const pageSizes: number[] = [];
  const record = (statement: string, identity: string) => {
    assert.equal(submitted, undefined, 'Only the original query can be submitted');
    assert(statement === sql || statement === sql + remotePredicate, statement);
    submitted = {statement, identity, rows: statement === sql
      ? scenario.rows : scenario.rows.filter(row => row[0] === 'a1')};
  };
  const page = (next: boolean) => {
    assert(submitted);
    const rows = scenario.paged ? (next ? submitted.rows.slice(2) : submitted.rows.slice(0, 2)) : submitted.rows;
    pageSizes.push(rows.length);
    return rows.map(row => [...row]);
  };
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: 'Bearer ' + token},
    routes: bigQuery ? [
      {method: 'POST', pathname: paths + '/jobs', handle(request) {
        const body = JSON.parse(request.body);
        const identity = body.jobReference.jobId;
        assert.match(identity, /^actql_[0-9a-f]{64}$/u);
        assert.deepEqual(body.jobReference, {projectId: 'acme-project', location: 'EU', jobId: identity});
        record(body.configuration.query.query, identity);
        return {rawBody: jobBody(identity, {state: 'RUNNING', query: body.configuration.query.query})};
      }},
      {method: 'GET', pathname: /\/jobs\/actql_[0-9a-f]{64}$/u, handle(request) {
        assert(submitted);
        assert.equal(request.pathname, paths + '/jobs/' + submitted.identity);
        assert.deepEqual(request.query, {location: 'EU'});
        return {rawBody: jobBody(submitted.identity, {query: submitted.statement})};
      }},
      {method: 'GET', pathname: /\/queries\/actql_[0-9a-f]{64}$/u, handle(request) {
        assert(submitted);
        assert.equal(request.pathname, paths + '/queries/' + submitted.identity);
        const next = pageSizes.length !== 0;
        assert.deepEqual(request.query, {location: 'EU', maxResults: '8', timeoutMs: '0',
          ...(next ? {pageToken: cursor} : {})});
        return {rawBody: bigQueryResults(submitted.identity, {rows: page(next), selectedFields: fields,
          total: String(submitted.rows.length), ...(scenario.paged && !next ? {token: cursor} : {})})};
      }},
    ] : [
      {method: 'POST', pathname: '/api/v2/statements', handle(request) {
        const identity = request.query.requestId;
        assert(identity);
        assert.match(identity, /^[a-f0-9-]{36}$/u);
        assert.equal(request.headers['x-snowflake-authorization-token-type'], 'OAUTH');
        record(JSON.parse(request.body).statement, identity);
        return {status: 202, rawBody: pending(handle)};
      }},
      {method: 'GET', pathname: '/api/v2/statements/' + handle, handle(request) {
        assert(submitted);
        const next = pageSizes.length !== 0;
        assert.deepEqual(request.query, next ? {partition: '1'} : {});
        if (next) return {body: {data: page(true)}};
        const rows = page(false);
        const parts = scenario.paged ? [rows.length, submitted.rows.length - rows.length] : [rows.length];
        return {rawBody: snowflakeResults({handle, parts, rows})};
      }},
    ],
  });
  const declaration = scenario.key === 'keyless'
    ? (bigQuery ? bigQueryOriginal.selected : snowflakeOriginal)
    : keyed[providerName][scenario.key];
  const environment = declaredSourceFixtureEnvironment(
    await readFile(new URL('spec/local-check-environment.json', local), 'utf8'), declaration,
  ).wire;
  const [view] = JSON.parse(environment).schema_snapshots;
  const authority = join(scratch.path, 'authority.key'), secret = join(scratch.path, 'provider-token');
  await writeFile(authority, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}),
    {mode: 0o600, flag: 'wx'});
  await writeFile(secret, token, {mode: 0o600, flag: 'wx'});
  const sourceConnection = providerName + ':' + providerName;
  const site = {version: 'actql-installed-' + providerName + '-site/0.1', apiOrigin: provider.origin,
    ...(bigQuery ? {credentialSecretPath: secret}
      : {authenticationType: 'OAUTH', tokenEnvironment, warehouse: 'ANALYTICS', role: 'READER'}),
    credentialAuthorityId: 'warehouse-fixture', credentialKeyId: 'key', credentialPrivateKeyPath: authority,
    environment: 'test', namespaceId: 'warehouse-fixture', siteGeneration: 1, siteKey: 'warehouse-fixture',
    caPath: provider.caPath, journalRoot: join(scratch.path, 'credential-journal')};
  const limits = {maxResponseBytes: 8192, maxTotalResponseBytes: 65536, maxNodes: 2000, maxDepth: 16,
    maxNameBytes: 4096, maxRows: 8, perPage: 8, maxPages: 4, maxRequests: 8, maxIdentityBytes: 1024,
    maxCursorBytes: 1024, maxTargetBytes: 8192, maxRouteComponentBytes: 1024, maxRequestBytes: 8192,
    maxSecretBytes: 1024, maxDeclarationBytes: 200000, maxDeclarationNodes: 20000,
    maxValueNodes: 1000, maxValueTextBytes: 4096, maxRowsWireBytes: 65536, maxRowsWireNodes: 4096,
    maxRowsWireDepth: 16, maxCaBytes: 8192, pollDelayMs: 0,
    ...(bigQuery ? {maxFields: 16, maxSchemaBytes: 4096, maxResults: 8, maximumBytesBilled: '1000000', timeoutMs: 0}
      : {maxColumns: 16, maxDescriptionBytes: 4096, maxPartitions: 4, timeoutSeconds: 60, maxContractPairs: 10}),
  };
  const profile = {version: 'actql-installed-' + providerName + '-source/0.1', ...target, limits,
    ...(scenario.key === 'keyless' ? {} : {key: scenario.key === 'single' ? [columns[0]] : columns.slice(0, 2)}),
    metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
      entries: [{...residentSourceFixturePermission('table-read', resource, 'read'),
        principal: {any_of: ['operator']}, connection: {any_of: [sourceConnection]}}]}),
    queryAliases: [{name: providerName + '.' + resource, sourceRef: view.source_ref,
      sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid}]};
  const body = (bigQuery ? bigQueryMetadata(fields) : snowflakeMetadata()).toString('base64');
  await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment, profile, siteFile, site,
    realization: 'row-source-acquired', sourceConnection, resources: [resource], results: ['records'],
    selectedConfiguration: {[metadataFile]: JSON.stringify({
      version: 'actql-' + providerName + '-read-metadata/0.1', ...target, apiOrigin: provider.origin,
      ...(bigQuery ? {body} : {bodies: [body]}),
    })}, sourceInOperatorConfig: true});
  if (!bigQuery) {
    const saved = process.env[tokenEnvironment];
    process.env[tokenEnvironment] = token;
    t.after(() => {
      if (saved === undefined) delete process.env[tokenEnvironment];
      else process.env[tokenEnvironment] = saved;
    });
  }
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory}});
  assert.deepEqual(provider.seen(), []);
  return {client, provider, scratch, pageSizes, get submitted() {return submitted;}};
}

for (const scenario of cases) {
  test('original warehouse key ' + providerName + ' ' + scenario.name, async t => {
    const value = await fixture(t, scenario);
    const {client, pageSizes} = value;
    const signal = AbortSignal.timeout(30_000);
    let phase = 'check';
    try {
      const originalWhere = 'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM ' +
        providerName + ".usage_30d WHERE ACCOUNT_ID = 'a1' |> RESULT records";
      const steps = [{filter: "ACCOUNT_ID <> 'excluded'", as: 'filtered'},
        {sort: [{field: 'ACCOUNT_ID', dir: 'asc', nulls: 'last'}], as: 'ordered'},
        {take: {count: 3}, as: 'picked'}];
      const program = {version: 'actql/0.1', id: 'warehouse_original_key',
        stages: [{id: 'scan', inputs: {remote: {connector: providerName, resource, view: 'records'}},
          steps, results: {rows: {from: 'picked', fields: columns}}}],
        results: {records: {from: {stage: 'scan', result: 'rows'}}}};
      const checked = scenario.hostOrder
        ? await client.check(program, {kind: 'program', scope: 'bound_input', signal})
        : await client.check(originalWhere, {kind: 'text', scope: 'bound_input', format: 'sql', signal});
      assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
      assert.deepEqual(value.provider.seen(), []);
      phase = 'start';
      const run = scenario.hostOrder
        ? await client.startSource(JSON.stringify(program), {format: 'json', signal})
        : await client.startSource(originalWhere, {format: 'sql', signal});
      phase = 'wait';
      const state = await run.wait({until: 'terminal', signal});
      phase = 'result';
      t.diagnostic(JSON.stringify({provider: providerName, case: scenario.name, sourceSha: native.sourceSha,
        run: run.ref, statement: value.submitted?.statement, pages: pageSizes,
        result: state.status, error: state.terminal_error}));
      assert.equal(state.control?.physical_stop, 'confirmed', JSON.stringify(state));
      assert.equal(value.submitted?.statement, scenario.hostOrder ? sql : sql + remotePredicate);
      assert.deepEqual(pageSizes, scenario.expectedPages);
      assert.deepEqual(value.provider.seen().map(request => request.method),
        ['POST', ...Array<string>((bigQuery ? 2 : 1) + (scenario.paged ? 1 : 0)).fill('GET')]);
      if (scenario.expected === 'duplicate') {
        assert.equal(state.status, 'failed', JSON.stringify(state));
        assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_INVALID_RESPONSE');
        assert.match(JSON.stringify(state.terminal_error), /returned a duplicate key/u);
        assert.equal(state.result_available, false);
        await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
      } else {
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        const actual = await run.result('records').all({signal});
        assert.deepEqual(JSON.parse(JSON.stringify(actual, (_, cell) => typeof cell === 'bigint' ? String(cell) : cell)),
          scenario.expected.map(([ACCOUNT_ID, ACTIVE_USERS, TREND]) => ({ACCOUNT_ID, ACTIVE_USERS, TREND})));
      }
      value.scratch.passed();
    } catch (issue) {
      t.diagnostic(JSON.stringify({provider: providerName, case: scenario.name, phase,
        failure: String(issue), statement: value.submitted?.statement, pages: pageSizes}));
      throw issue;
    } finally {
      await client.close();
    }
  });
}
