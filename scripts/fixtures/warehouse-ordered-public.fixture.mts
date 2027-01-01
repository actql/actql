import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import type {AddressInfo} from 'node:net';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {workflowWorkObservation} from '../../adapters/host-node/fixtures/work-observation.fixture.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../adapters/site-node/https-exchange-fixture.mjs';
import {metadataBody as bigQueryMetadata, jobBody} from '../../adapters/connectors/bigquery/test/bigquery-provider-data.fixture.mjs';
import {metadataBody as snowflakeMetadata, pending} from '../../adapters/connectors/snowflake/test/snowflake-response.fixture.mjs';
import bigQueryDeclarations from '../../adapters/connectors/bigquery/test/warehouse-order-declaration.fixture.json' with {type: 'json'};
import snowflakeDeclarations from '../../adapters/connectors/snowflake/test/warehouse-order-declaration.fixture.json' with {type: 'json'};
import {createOwnedScratch} from '../owned-scratch.mjs';
import {residentSourceFixturePermission} from '../test-native-local-source-result.mjs';
import {canonicalJson} from './configuration-wire.mjs';
import {combineSourceFixtureEnvironments, declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';
import {writeNativeDuckDbSources} from './native-duckdb-query-adoption.mjs';
import {adoptHttpsSiteForTest} from './native-https-site-adoption.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';
import {readCommittedRunSourceEvidence} from './two-source-public-query.mjs';

const providerName = process.env.ACTQL_TEST_ORDERED_WAREHOUSE;
const execFileAsync = promisify(execFile);
assert(providerName === 'bigquery' || providerName === 'snowflake');
const bigQuery = providerName === 'bigquery';
const consumer = process.env.ACTQL_TEST_WAREHOUSE_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const resolve = createRequire(join(consumer, 'package.json')).resolve;
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolve('@actql/node')).href);
const {getSubmissionOutcome}: typeof import('@actql/sdk') = await import(pathToFileURL(resolve('@actql/sdk')).href);
const {DuckDBInstance}: typeof import('@duckdb/node-api') = await import(pathToFileURL(resolve('@duckdb/node-api')).href);
const local = new URL('.', pathToFileURL(resolve('@actql/local-node')));
const runtime = dirname(dirname(binary));
const cliRuntime = await nativeLocalAdoptionRuntimeForTest(runtime);
const [native, node] = await Promise.all([
  readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
  readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
]);
assert.equal(native.sourceSha, node.sourceSha);
assert.equal(native.localRuntime.sha256, node.localRuntime.sha256);
if (process.env.GITHUB_SHA) assert.equal(native.sourceSha, process.env.GITHUB_SHA);

const resource = 'usage_30d';
const queryTable = providerName + '.' + resource;
const sourceConnection = providerName + ':' + providerName;
const target = bigQuery
  ? {connectorId: 'bigquery', resource, project: 'acme-project', dataset: 'product', table: 'usage', location: 'EU'}
  : {connectorId: 'snowflake', resource, database: 'PRODUCT', schema: 'USAGE', table: 'USAGE_30D'};
const warehouseRelation = bigQuery ? '`acme-project`.`product`.`usage`' : '"PRODUCT"."USAGE"."USAGE_30D"';
const witness = ['__actql_order_probe', '__actql_order_full', '__actql_order_invalid', '__actql_order_position'];
const columns = ['ID', 'SCORE'];
const baseRows: ReadonlyArray<readonly [number | null, number | null]> = [[3, null], [2, 4], [1, 4]];
const nineRows: typeof baseRows = [...baseRows, [4, 7], [5, 8], [6, 9], [7, 10], [8, 11], [9, 12]];
const results = 'records';
const where = 'SCORE IS NULL';
const order = 'ORDER BY SCORE ASC NULLS LAST';
const canonicalRows = (value: unknown): unknown => JSON.parse(JSON.stringify(value,
  (_, cell) => typeof cell === 'bigint' ? cell.toString() : cell));
const fields = (keyNullable: boolean) => columns.map(name =>
  ({name, type: 'INT64', mode: name === 'ID' && !keyNullable ? 'REQUIRED' : 'NULLABLE'}));

function metadata() {
  if (bigQuery) return bigQueryMetadata(fields(false));
  const original = JSON.parse(snowflakeMetadata().toString('utf8'));
  original.resultSetMetaData.numRows = 2;
  original.resultSetMetaData.partitionInfo = [{rowCount: 2}];
  original.data = [
    ['PRODUCT', 'USAGE', 'USAGE_30D', 'ID', '1', 'NO', 'NUMBER', '10', '0', null],
    ['PRODUCT', 'USAGE', 'USAGE_30D', 'SCORE', '2', 'YES', 'NUMBER', '10', '0', null],
  ];
  return Buffer.from(JSON.stringify(original));
}

// Run the received statement in an independent local SQL engine after replacing
// just the fixed table name and vendor type primitives. The window, predicates,
// sorting, validation bits and final LIMIT are the actual received SQL.
async function warehouse(t: TestContext, rows: typeof baseRows) {
  const db = await DuckDBInstance.create(':memory:');
  const conn = await db.connect();
  t.after(() => {
    conn.closeSync();
    db.closeSync();
  });
  await conn.run('CREATE TABLE ordered_records(ID BIGINT, SCORE BIGINT)');
  for (const [id, score] of rows) {
    const values = [id, score].map(cell => cell === null ? 'NULL' : String(cell));
    await conn.run('INSERT INTO ordered_records VALUES (' + values.join(', ') + ')');
  }
  return {
    async execute(statement: string) {
      assert.equal(statement.split(warehouseRelation).length, 2, statement);
      let portable = statement.replace(warehouseRelation, 'ordered_records');
      if (bigQuery) {
        portable = portable.replaceAll('`', '"').replaceAll("'INT64'", "'BIGINT'");
      } else {
        portable = portable
          .replace(/IS_DECIMAL\(TO_VARIANT\(("ID"|"SCORE")\)\)/g, "TYPEOF($1) = 'BIGINT'")
          .replace(/TRY_TO_DECIMAL\(TO_VARCHAR\(("ID"|"SCORE")\), 10, 0\)/g, 'TRY_CAST($1 AS DECIMAL(10,0))')
          .replaceAll('NUMBER(19,0)', 'DECIMAL(19,0)');
      }
      return (await conn.runAndReadAll(portable)).getRowObjects();
    },
    async hostRows(offset: number, limit: number, residual: boolean) {
      const sql = 'SELECT ID, SCORE FROM ordered_records' +
        (residual ? ' WHERE ' + where : '') + ' ' + order + ', ID ASC LIMIT ' + limit + ' OFFSET ' + offset;
      return (await conn.runAndReadAll(sql)).getRowObjects();
    },
  };
}

function cellWire(value: unknown): string | null {
  return value === null ? null : String(value);
}

async function unusedDuckDbFixture(directory: string) {
  const database = join(directory, 'unrelated.duckdb');
  const db = await DuckDBInstance.create(database);
  const connection = await db.connect();
  try {
    await connection.run('CREATE TABLE records(id INTEGER, amount INTEGER)');
    await connection.run('INSERT INTO records VALUES (900, 90)');
  } finally {
    connection.closeSync();
    db.closeSync();
  }
  const {configurationDirectory} = await writeNativeDuckDbSources({
    directory: join(directory, 'unrelated-registration'),
    sources: [{database, schema: 'main', table: 'records', alias: 'unrelated.records'}],
  }, fileURLToPath(local), join(consumer!, 'package.json'), runtime);
  const environment = await readFile(join(configurationDirectory, 'environment.json'), 'utf8');
  return {
    environment,
    async prepareOperator(configuration: string) {
      const file = 'source-installation.json';
      const path = join(configuration, 'config.json');
      const config = JSON.parse(await readFile(path, 'utf8'));
      assert.equal(config.native.local.source_file, 'config.json');
      assert.equal(config.native.source.kind, 'https_site');
      config.native.local.source_file = file;
      config.native.local.installation_files.push(file);
      config.native.local.installation_files.sort();
      await Promise.all([
        writeFile(path, canonicalJson(config)),
        copyFile(join(configurationDirectory, file), join(configuration, file)),
        copyFile(database, join(dirname(configuration), 'unrelated.duckdb')),
      ]);
    },
  };
}

async function fixture(t: TestContext, keyed: boolean, rows: typeof baseRows, nullRequiredColumn = false,
  observe?: {unrelatedDuckDb: boolean; connection: ReturnType<typeof workflowWorkObservation>['connection']},
  configuredHttps = false) {
  const data = await warehouse(t, rows);
  const execute = async (statement: string) => {
    const returned = await data.execute(statement);
    if (!nullRequiredColumn) return returned;
    assert.equal(returned.length, 1);
    assert.equal(returned[0].__actql_order_probe, false);
    assert.notEqual(returned[0].ID, null);
    return [{...returned[0], ID: null}];
  };
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: providerName + '-ordered-acquisition-', label: 'Warehouse ordered acquisition'});
  const directory = join(scratch.path, 'host'), configuration = join(directory, 'source');
  let statement: string | undefined;
  let identity: string | undefined;
  let physicalRows: Array<Record<string, unknown>> | undefined;
  const metadataFile = providerName + '-metadata.json', siteFile = providerName + '-site.json';
  const token = 'local-warehouse-fixture-token';
  const paths = '/bigquery/v2/projects/acme-project';
  const snowHandle = () => 'ordered-statement-' + identity;
  const requireJob = (pathname: string, route: 'jobs' | 'queries') => {
    assert(identity && statement);
    assert.equal(pathname, paths + '/' + route + '/' + identity);
    return {id: identity, sql: statement};
  };
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: 'Bearer ' + token},
    routes: bigQuery ? [
      {method: 'POST', pathname: paths + '/jobs', async handle(request) {
        assert.equal(identity, undefined);
        const body = JSON.parse(request.body);
        const {jobId} = body.jobReference;
        assert.match(jobId, /^actql_[0-9a-f]{64}$/);
        assert.deepEqual(body.jobReference, {jobId, location: 'EU', projectId: 'acme-project'});
        const {query: sql} = body.configuration.query;
        assert.deepEqual(body.configuration.query, {query: sql, useLegacySql: false, maximumBytesBilled: '1000000'});
        identity = jobId;
        statement = sql;
        physicalRows = await execute(sql);
        return {rawBody: jobBody(jobId, {state: 'RUNNING', query: sql})};
      }},
      {method: 'GET', pathname: /\/jobs\/actql_[0-9a-f]{64}$/, handle(request) {
        const job = requireJob(request.pathname, 'jobs');
        assert.deepEqual(request.query, {location: 'EU'});
        return {rawBody: jobBody(job.id, {query: job.sql})};
      }},
      {method: 'GET', pathname: /\/queries\/actql_[0-9a-f]{64}$/, handle(request) {
        const job = requireJob(request.pathname, 'queries');
        assert.deepEqual(request.query, {location: 'EU', maxResults: '8', timeoutMs: '0'});
        assert(physicalRows);
        const delegated = job.sql.startsWith('WITH __actql_order_seed');
        const selectedFields = delegated ? [...fields(true),
          ...witness.map((name, i) => ({name, type: i === 0 ? 'BOOLEAN' : 'INTEGER', mode: 'REQUIRED'}))]
          : fields(false);
        return {body: {kind: 'bigquery#getQueryResultsResponse',
          jobReference: {projectId: 'acme-project', jobId: job.id, location: 'EU'}, jobComplete: true,
          schema: {fields: selectedFields}, totalRows: String(physicalRows.length),
          rows: physicalRows.map(row => ({f: selectedFields.map(({name}) => ({v: cellWire(row[name])}))}))}};
      }},
    ] : [
      {method: 'POST', pathname: '/api/v2/statements', async handle(request) {
        assert.equal(identity, undefined);
        assert.equal(request.headers['x-snowflake-authorization-token-type'], 'OAUTH');
        const id = request.query.requestId;
        assert(id);
        assert.match(id, /^[0-9a-f-]{36}$/);
        assert.deepEqual(request.query, {requestId: id});
        const body = JSON.parse(request.body);
        const {statement: sql} = body;
        assert.deepEqual(body, {statement: sql, parameters: {multi_statement_count: '1'},
          role: 'READER', warehouse: 'ANALYTICS', timeout: 60});
        identity = id;
        statement = sql;
        physicalRows = await execute(sql);
        return {status: 202, rawBody: pending(snowHandle())};
      }},
      {method: 'GET', pathname: /^\/api\/v2\/statements\/ordered-statement-/, handle(request) {
        assert(identity && statement && physicalRows);
        assert.equal(request.pathname, '/api/v2/statements/' + snowHandle());
        assert.deepEqual(request.query, {});
        const delegated = statement.startsWith('WITH __actql_order_seed');
        const rowType = [
          {name: 'ID', type: 'FIXED', precision: 10, scale: 0, nullable: delegated},
          {name: 'SCORE', type: 'FIXED', precision: 10, scale: 0, nullable: true},
          ...(delegated ? witness.map((name, index) => index === 0 ? {name, type: 'BOOLEAN', nullable: true}
            : {name, type: 'FIXED', precision: 19, scale: 0, nullable: true}) : []),
        ];
        return {body: {statementHandle: snowHandle(), sqlState: '00000', resultSetMetaData: {
          format: 'jsonv2', numRows: physicalRows.length, rowType, partitionInfo: [{rowCount: physicalRows.length}],
        }, data: physicalRows.map(row => rowType.map(({name}) => cellWire(row[name])))}};
      }},
    ],
  });
  const environment = declaredSourceFixtureEnvironment(
    await readFile(new URL('spec/local-check-environment.json', local), 'utf8'),
    (bigQuery ? bigQueryDeclarations : snowflakeDeclarations)[keyed ? 'keyed' : 'keyless'],
  ).wire;
  const [view] = JSON.parse(environment).schema_snapshots;
  const unrelated = observe?.unrelatedDuckDb ? await unusedDuckDbFixture(scratch.path) : undefined;
  const authority = join(scratch.path, 'authority.key'), secret = join(scratch.path, 'provider-token');
  await writeFile(authority, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}),
    {mode: 0o600, flag: 'wx'});
  await writeFile(secret, token, {mode: 0o600, flag: 'wx'});
  const tokenEnvironment = 'ACTQL_TEST_ORDERED_SNOWFLAKE_TOKEN';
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
    ...(keyed ? {key: ['ID']} : {}),
    metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
      entries: [{...residentSourceFixturePermission('table-read', resource, 'read'),
        principal: {any_of: ['operator']}, connection: {any_of: [sourceConnection]}}]}),
    queryAliases: [{name: queryTable, sourceRef: view.source_ref,
      sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid}]};
  const body = metadata().toString('base64');
  const account = await adoptHttpsSiteForTest({directory, artifactDirectory: runtime,
    environment: unrelated ? combineSourceFixtureEnvironments(environment, environment, unrelated.environment) : environment,
    ...(unrelated ? {prepareOperator: unrelated.prepareOperator} : {}), profile, siteFile, site,
    realization: 'row-source-acquired', sourceConnection, resources: [resource], results: [results],
    selectedConfiguration: {[metadataFile]: JSON.stringify({
      version: 'actql-' + providerName + '-read-metadata/0.1', ...target, apiOrigin: provider.origin,
      ...(bigQuery ? {body} : {bodies: [body]}),
    })}, sourceInOperatorConfig: true, configuredHttps});
  if (!bigQuery) {
    const saved = process.env[tokenEnvironment];
    process.env[tokenEnvironment] = token;
    t.after(() => {
      if (saved === undefined) delete process.env[tokenEnvironment];
      else process.env[tokenEnvironment] = saved;
    });
  }
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, ...(observe ? {observation: observe.connection} : {})}});
  assert.deepEqual(provider.seen(), []);
  function nextStatement() {
    assert(identity && statement && physicalRows);
    identity = statement = physicalRows = undefined;
  }
  return {client, scratch, directory, configuration, account, provider, data, nextStatement, get statement() {return statement;},
    get identity() {return identity;}, get physicalRows() {return physicalRows;}};
}

async function explainWarehouseOverHttps(original: Awaited<ReturnType<typeof fixture>>,
  sql: string, format: 'sql' | 'aql-text', signal: AbortSignal) {
  const hostModule: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolve('@actql/local-node/http-host')).href);
  const tlsRoot = join(original.scratch.path, 'explanation-tls');
  await mkdir(tlsRoot, {recursive: true, mode: 0o700});
  const {ca, key, cert} = await fixtureCertificates(tlsRoot);
  const trusted = getCACertificates('default');
  let starts = 0;
  const host = await hostModule.openInstalledRemoteHttpHost({directory: original.directory,
    authenticate: header => header === 'Bearer warehouse-explanation' ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
      currentAccount: principal => principal === 'operator' ? original.account : undefined,
      observe(event) {if (event === 'physical_start_reserved') starts++;}},
  });
  const server = createServer({key, cert}, host.handler);
  try {
    setDefaultCACertificates([...trusted, ca.toString('utf8')]);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const client = await connect({mode: 'remote', durability: 'durable', token: 'warehouse-explanation',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`});
    try {
      const explanation = await client.explain(sql, {format, signal});
      assert.equal(starts, 0, 'HTTPS Explain reserves no physical start');
      return explanation;
    } finally {await client.close();}
  } finally {
    try {
      server.closeAllConnections();
      if (server.listening) await new Promise<void>((done, reject) =>
        server.close(error => error ? reject(error) : done()));
    } finally {
      setDefaultCACertificates(trusted);
      await host.close();
    }
  }
}

async function checkTextOrder(
  t: TestContext,
  original: Awaited<ReturnType<typeof fixture>>,
  sql: string,
  format: 'sql' | 'aql-text',
  expected: unknown,
  delegatedStatement?: string,
  explainOverHttps = false,
) {
  const {client, provider} = original;
  original.nextStatement();
  const before = provider.seen().length;
  const signal = AbortSignal.timeout(30_000);
  const checked = await client.check(sql, {kind: 'text', scope: 'bound_input', format, signal});
  assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
  assert.equal(provider.seen().length, before);
  const journal = new DatabaseSync(join(original.directory, 'state/client.sqlite3'), {readOnly: true});
  const accepted = () => journal.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()?.n;
  let contract: string;
  try {
    const priorRuns = accepted();
    await writeFile(join(original.configuration, 'read-only-explain.aql'), sql);
    const cli = JSON.parse((await execFileAsync(binary!, ['--mode', 'local', '--config-root', original.configuration,
      '--config-file', 'config.json', 'explain', '--format', format, '--program-file', 'read-only-explain.aql',
      '--explanation-json'], {cwd: original.directory, encoding: 'utf8', timeout: 30_000,
      env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: cliRuntime}})).stdout);
    const sdk = await client.explain(sql, {format, signal});
    const acquisition = (report: {context: {items: ReadonlyArray<{kind: string; acquisition_method?: string;
      not_delegated_reason?: string | null; source_view?: {contract_cid: string}}>}}) => {
      const candidates = report.context.items.filter(item => item.kind === 'source');
      assert.equal(candidates.length, 1);
      const [source] = candidates;
      assert(Object.hasOwn(source, 'acquisition_method') && typeof source.acquisition_method === 'string');
      assert(Object.hasOwn(source, 'not_delegated_reason') &&
        (source.not_delegated_reason === null || typeof source.not_delegated_reason === 'string'));
      return {method: source.acquisition_method, reason: source.not_delegated_reason,
        contract: source.source_view?.contract_cid};
    };
    const planned = acquisition(sdk);
    assert.deepEqual(acquisition(cli), planned);
    assert.equal(sdk.plan.provider_io, 0);
    assert.equal(cli.plan.provider_io, 0);
    if (explainOverHttps) {
      const https = await explainWarehouseOverHttps(original, sql, format, signal);
      assert.deepEqual(acquisition(https), planned);
      assert.equal(https.plan.provider_io, 0);
    }
    assert.equal(accepted(), priorRuns);
    assert.equal(provider.seen().length, before);
    assert.equal(planned.method, delegatedStatement === undefined ? 'whole' : 'ordered_candidate');
    if (delegatedStatement === undefined) assert.equal(typeof planned.reason, 'string');
    else assert.equal(planned.reason, null);
    assert(planned.contract);
    contract = planned.contract;
  } finally {journal.close();}
  const run = await client.run(sql, {format, signal});
  const state = await run.wait({until: 'terminal', signal});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.deepEqual(provider.seen().slice(before).map(request => request.method),
    bigQuery ? ['POST', 'GET', 'GET'] : ['POST', 'GET']);
  assert(original.statement && original.identity && original.physicalRows);
  const actual = canonicalRows(await run.result(results).all({signal}));
  assert.deepEqual(actual, expected);
  const receipt = readCommittedRunSourceEvidence(original.directory, run.ref.runDefinitionCid, []);
  assert.deepEqual(receipt.map(source => source.source_contract_cid), [contract]);
  assert.equal(receipt[0].completeness, 'complete');
  const explanation = await run.explain({signal});
  assert.deepEqual(explanation.run_ref, run.ref);
  const decisions = explanation.execution_attempts?.flatMap(attempt => attempt.source_pushdown ?? []) ?? [];
  const orderDecisions = decisions.filter(step => step.operation === 'order_by' || step.operation === 'limit');
  if (delegatedStatement !== undefined) {
    assert.equal(original.statement, delegatedStatement);
    assert.equal(original.physicalRows.length, 1);
    assert.equal(String(original.physicalRows[0]?.__actql_order_full), String(nineRows.length));
    assert.equal(String(original.physicalRows[0]?.__actql_order_invalid), '0');
    assert.deepEqual(orderDecisions.map(step => [step.operation, step.decision]),
      [['order_by', 'exact'], ['limit', 'exact']]);
  } else {
    assert.doesNotMatch(original.statement, /ROW_NUMBER|ORDER BY|LIMIT/i);
    assert.equal(original.physicalRows.length, baseRows.length);
    assert(!orderDecisions.some(step => step.decision === 'exact'));
  }
  t.diagnostic(JSON.stringify({provider: providerName, format, query: sql, sourceSha: native.sourceSha,
    run: run.ref, identity: original.identity, sql: original.statement,
    transferred: original.physicalRows.length, result: actual, decisions}));
}

async function checkOmittedRequiredNull(t: TestContext, statement: string, document: string) {
  const value = await fixture(t, true, nineRows, true);
  const {client, provider} = value;
  const signal = AbortSignal.timeout(30_000);
  try {
    const checked = await client.check(JSON.parse(document), {kind: 'program', scope: 'bound_input', signal});
    assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
    const run = await client.run(document, {format: 'json', signal});
    const state = await run.wait({until: 'terminal', signal});
    assert.equal(value.statement, statement);
    assert.deepEqual(provider.seen().map(request => request.method), bigQuery ? ['POST', 'GET', 'GET'] : ['POST', 'GET']);
    assert.equal(value.physicalRows?.length, 1);
    assert.equal(value.physicalRows[0].__actql_order_probe, false);
    assert.equal(String(value.physicalRows[0].__actql_order_invalid), '0');
    assert.equal(value.physicalRows[0].ID, null);
    assert.equal(cellWire(value.physicalRows[0].SCORE), '4');
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_INVALID_RESPONSE');
    await assert.rejects(run.result(results).all({signal}), {code: 'ResultUnavailable'});
    t.diagnostic(JSON.stringify({provider: providerName, case: 'normal row with omitted required NULL',
      sourceSha: native.sourceSha, run: run.ref, terminal: state.terminal_error, resultAvailable: false}));
    value.scratch.passed();
  } finally {
    await client.close();
  }
}

if (process.env.ACTQL_TEST_WAREHOUSE_UNUSED_DUCKDB === '1') {
  test('the same warehouse query acquires only its selected HTTP source', async t => {
    const {createHostObservationConnection}: typeof import('@actql/local-node/observation') =
      await import(pathToFileURL(resolve('@actql/local-node/observation')).href);
    const query = 'SELECT ID, SCORE FROM ' + queryTable + ' ' + order + ' LIMIT 3 |> RESULT ' + results;
    const expected = [{ID: '1', SCORE: '4'}, {ID: '2', SCORE: '4'}, {ID: '3', SCORE: null}];
    type Observation = {rows: unknown; requests: (string | undefined)[]; statement: string};
    const observations: Observation[] = [];
    for (const unrelatedDuckDb of [false, true]) {
      await t.test(unrelatedDuckDb ? 'unrelated DuckDB registered' : 'HTTP source only', async t => {
        const work = workflowWorkObservation({createObservation: createHostObservationConnection});
        const value = await fixture(t, true, baseRows, false, {unrelatedDuckDb, connection: work.connection});
        const {client, provider} = value;
        let proof: Observation;
        try {
          const signal = AbortSignal.timeout(30_000);
          const checked = await client.check(query, {kind: 'text', format: 'sql', scope: 'bound_input', signal});
          assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
          assert.deepEqual(provider.seen(), []);
          const run = await client.run(query, {format: 'sql', signal});
          const state = await run.wait({until: 'terminal', signal});
          assert.equal(state.status, 'succeeded', JSON.stringify(state));
          assert.equal(state.control?.physical_stop, 'confirmed');
          const rows = canonicalRows(await run.result(results).all({signal}));
          assert.deepEqual(rows, expected);
          const requests = provider.seen().map(request => request.method);
          assert.deepEqual(requests, bigQuery ? ['POST', 'GET', 'GET'] : ['POST', 'GET']);
          assert(value.statement);
          proof = {rows, requests, statement: value.statement};
        } finally {
          await client.close();
        }
        const counts = work.snapshot();
        assert(counts.complete, JSON.stringify(counts));
        assert.equal(counts.sourceAcquisitionStarts, 1);
        assert.equal(counts.modelCallStarts, 0);
        assert.equal(counts.effectReplacementReturns, 0);
        observations.push(proof);
        value.scratch.passed();
      });
    }
    assert.equal(observations.length, 2);
    assert.deepEqual(observations[1], observations[0]);
  });
}

const scenarios = [
  {name: 'keyless order', keyed: false, rows: baseRows, offset: 0},
  {name: 'first tied row', keyed: true, rows: nineRows, offset: 0},
  {name: 'second tied row at the row limit', keyed: true, rows: nineRows, offset: 1, limit: 8},
  {name: 'NULL last', keyed: true, rows: nineRows, offset: 8},
  {name: 'empty offset', keyed: true, rows: nineRows, offset: 9},
  {name: 'duplicate outside the slice', keyed: true, rows: [...nineRows.slice(0, -1), [8, 12]] as typeof baseRows,
    offset: 0, invalid: 2},
  {name: 'null key outside the slice', keyed: true, rows: [...baseRows, [null, 9]] as typeof baseRows,
    offset: 0, invalid: 1},
  {name: 'residual WHERE', keyed: true, rows: baseRows, offset: 0, residual: true},
] as const;

for (const scenario of scenarios) {
  test('warehouse order ' + providerName + ' ' + scenario.name, async t => {
    const explainOverHttps = scenario.name === 'first tied row' || scenario.name === 'residual WHERE';
    const value = await fixture(t, scenario.keyed, scenario.rows, false, undefined, explainOverHttps);
    const {client, provider} = value;
    const signal = AbortSignal.timeout(30_000);
    const residual = 'residual' in scenario;
    const limit = 'limit' in scenario ? scenario.limit : 1;
    const program = {
      version: 'actql/0.1', id: 'warehouse_order',
      stages: [{id: 'scan', inputs: {remote: {connector: providerName, resource, view: 'records'}},
        steps: [
          ...(residual ? [{filter: where, as: 'filtered'}] : []),
          {sort: [{field: 'SCORE', dir: 'asc', nulls: 'last'}], as: 'ordered'},
          {take: {count: limit, offset: scenario.offset}, as: 'picked'},
        ],
        results: {rows: {from: 'picked', fields: columns}}}],
      results: {[results]: {from: {stage: 'scan', result: 'rows'}}},
    };
    const document = JSON.stringify(program);
    const observe = () => ({
      provider: providerName, case: scenario.name, sourceSha: native.sourceSha,
      identity: value.identity, sql: value.statement, transferred: value.physicalRows?.length,
      requests: provider.seen().map(request => [request.method, request.pathname, request.query]),
    });
    let phase = 'check';
    try {
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input', signal});
      assert.deepEqual(provider.seen(), []);
      if (!scenario.keyed) {
        assert('report' in checked && checked.report.verdict === 'invalid', JSON.stringify(checked));
        assert(checked.report.reasons.some(({code, location}) => code === 'program_invalid' &&
          location?.kind === 'structured' && location.pointer === '/stages/0/steps/0'), JSON.stringify(checked));
        phase = 'keyless submission';
        const submissionRef = client.newSubmission({nonce: 'warehouse-keyless-order'});
        const expected = {code: 'ClientProgramOrderUnresolved', classification: 'operation_failed'};
        await assert.rejects(client.run(document, {format: 'json', submissionRef, signal}), (cause: unknown) => {
          const outcome = getSubmissionOutcome(cause);
          assert(outcome?.kind === 'not_accepted');
          assert.deepEqual(outcome.problem, expected);
          assert.deepEqual(outcome.submissionRef, submissionRef);
          return true;
        });
        phase = 'keyless lookup';
        const lookup = await client.lookupSubmission(submissionRef, {signal});
        assert(lookup.kind === 'not_accepted');
        assert.deepEqual(lookup.problem, expected);
        assert.deepEqual(provider.seen(), []);
        console.log(JSON.stringify({provider: providerName, case: scenario.name, sourceSha: native.sourceSha,
          check: checked, requests: 0}));
        value.scratch.passed();
        return;
      }
      assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
      phase = 'submission';
      const run = await client.run(document, {format: 'json', signal});
      phase = 'terminal';
      const state = await run.wait({until: 'terminal', signal});
      assert.equal(state.control?.physical_stop, 'confirmed', JSON.stringify(state));
      phase = 'warehouse acquisition';
      assert.deepEqual(provider.seen().map(request => request.method), bigQuery ? ['POST', 'GET', 'GET'] : ['POST', 'GET']);
      assert(value.statement && value.identity && value.physicalRows);
      assert.equal(value.statement.startsWith('WITH __actql_order_seed'), !residual);
      if (residual) {
        assert.doesNotMatch(value.statement, /ROW_NUMBER|LIMIT/);
        assert.equal(value.physicalRows.length, baseRows.length);
      } else {
        assert.match(value.statement, /COUNT\(\*\) OVER \(PARTITION BY __actql_order_probe,/);
        assert.match(value.statement, /COUNT\(CASE WHEN NOT __actql_order_probe THEN 1 END\) OVER \(\)/);
        assert(value.statement.endsWith(' LIMIT ' + limit));
        const returned = Math.min(limit, Math.max(0, scenario.rows.length - scenario.offset));
        assert.equal(value.physicalRows.length, 'invalid' in scenario ? 1 : Math.max(1, returned));
        assert.equal(String(value.physicalRows[0]?.__actql_order_full), String(scenario.rows.length));
      }
      if ('invalid' in scenario) {
        assert.equal(state.status, 'failed', JSON.stringify(state));
        assert.equal(state.result_available, false);
        assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_INVALID_RESPONSE');
        assert.equal(value.physicalRows[0]?.__actql_order_probe, true);
        assert.equal(String(value.physicalRows[0]?.__actql_order_invalid), String(scenario.invalid));
        assert.equal(value.physicalRows[0]?.ID, null);
        assert.equal(value.physicalRows[0]?.SCORE, null);
        await assert.rejects(run.result(results).all({signal}), {code: 'ResultUnavailable'});
        t.diagnostic(JSON.stringify({...observe(), run: run.ref,
          validation: scenario.invalid, terminal: state.terminal_error, resultAvailable: false}));
      } else {
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        const expected = (await value.data.hostRows(scenario.offset, limit, residual))
          .map(row => ({ID: cellWire(row.ID), SCORE: cellWire(row.SCORE)}));
        phase = 'result';
        const actual = canonicalRows(await run.result(results).all({signal}));
        assert.deepEqual(actual, expected);
        if (!residual) {
          assert.equal(value.physicalRows[0]?.__actql_order_probe, expected.length === 0);
          assert.equal(String(value.physicalRows[0]?.__actql_order_invalid), '0');
        }
        t.diagnostic(JSON.stringify({...observe(), run: run.ref, result: actual}));
        phase = 'explain';
        const explanation = await run.explain({signal});
        assert.deepEqual(explanation.run_ref, run.ref);
        const decisions = explanation.execution_attempts?.flatMap(attempt => attempt.source_pushdown ?? []) ?? [];
        const orderDecisions = decisions.filter(step => step.operation === 'order_by' || step.operation === 'limit');
        assert.equal(orderDecisions.length, 2, JSON.stringify(explanation.execution_attempts));
        assert.deepEqual(orderDecisions.map(step => step.operation), ['order_by', 'limit']);
        for (const decision of orderDecisions) {
          if (residual) {
            assert(decision.decision === 'residual');
            assert.equal(decision.reason, 'earlier_residual');
          } else {
            assert.equal(decision.decision, 'exact');
          }
        }
        t.diagnostic(JSON.stringify({provider: providerName, case: scenario.name, sourceSha: native.sourceSha,
          run: explanation.run_ref, decisions}));
        if (scenario.name === 'first tied row') {
          const statement = value.statement;
          const suffix = ' LIMIT 1 |> RESULT ' + results;
          await checkTextOrder(t, value,
            'SELECT ID, SCORE FROM ' + queryTable + ' ' + order + suffix,
            'sql', expected, statement, explainOverHttps);
          await checkTextOrder(t, value,
            'FROM ' + queryTable + ' |> SELECT ID, SCORE |> ' + order + ' |>' + suffix,
            'aql-text', expected, statement);
          await checkTextOrder(t, value,
            'SELECT ID FROM ' + queryTable + ' ' + order + suffix,
            'sql', expected.map(row => ({ID: row.ID})), statement);
          const projected = {...program, stages: program.stages.map(stage => ({
            ...stage, steps: [...stage.steps, {select: ['SCORE'], as: 'projected'}],
            results: {rows: {from: 'projected', fields: ['SCORE']}},
          }))};
          await checkOmittedRequiredNull(t, statement, JSON.stringify(projected));
        }
        if (scenario.name === 'residual WHERE') {
          const [first] = (await value.data.hostRows(0, 1, false))
            .map(row => ({ID: cellWire(row.ID), SCORE: cellWire(row.SCORE)}));
          await checkTextOrder(t, value,
            'SELECT ID, SCORE AS GRADE FROM ' + queryTable + ' ORDER BY GRADE ASC NULLS LAST LIMIT 1 |> RESULT ' + results,
            'sql', [{ID: first.ID, GRADE: first.SCORE}], undefined, explainOverHttps);
          await checkTextOrder(t, value,
            'FROM ' + queryTable + ' |> SELECT ID, SCORE, SCORE IS NULL AS MARK |> ' + order + ' |> LIMIT 1 |> RESULT ' + results,
            'aql-text', [{...first, MARK: first.SCORE === null}]);
        }
      }
      value.scratch.passed();
    } catch (issue) {
      t.diagnostic(JSON.stringify({...observe(), phase}));
      throw issue;
    } finally {
      await client.close();
    }
  });
}
