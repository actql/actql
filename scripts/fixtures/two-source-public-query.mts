// One public acceptance implementation for source tests and the pack-once
// consumer. Callers supply ordinary public entry points, never a replacement
// compiler, source provider, acquisition implementation or expected output.
import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {Server, ServerOptions} from 'node:https';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {exercisePublicQueryInput} from './public-query-input.mjs';
import type {PublicQuerySuccess} from './public-query-input.mjs';
import type {Client, DynamicRow, HostCapacityPolicy, NodeConnectionOptions, RunReference, SourceProfilePaths} from '@actql/node';
import type {openInstalledRemoteHttpHost} from '../../packages/local-node/http-host.d.ts';

type FixtureCell = number | string | null;
type FixtureRow = Record<string, FixtureCell> & {id: number};
type FixtureColumn = {name: string; contract: Record<string, unknown>};
type FixtureResult = {rows: readonly FixtureRow[]; columns: readonly FixtureColumn[]};
type FixtureContract = {cid: string; id: string; version: string; kind: string;
  body: {fields: Record<string, {type: string; nullable: boolean}>}};
type SourceView = {contract_cid: string; connector_id: string; connector_version: string;
  output: {schema: {id: string; version: string; cid: string}}};
export type FixtureEnvironment = {
  host_policy_profile: {capacity: HostCapacityPolicy};
  source_views: SourceView[];
  schema_snapshots: {source_ref: string; source_contract_cid: string; source_view_contract_cid: string;
    carrier_schema_contract_cid: string}[];
  contract_registry: FixtureContract[];
  connector_catalogs: {catalog_cid: string; connector_id: string; connector_version: string;
    contracts: FixtureContract[]; source_views: SourceView[]}[];
  connector_capabilities: {source_contract_cid: string; source_view_contract_cid: string;
    capability_contract_cids: string[]}[];
  evidence_bundle_cid: string;
};
type SourceName = 'left' | 'right';
type DatabaseName = SourceName | 'equal_content';
type ProfileName = SourceName | 'right_equal' | 'right_missing' | 'left_broad' | 'right_broad' | 'right_missing_broad';
type BasicFixture = {
  initialFromJoin?: boolean;
  rows: Record<SourceName, readonly FixtureRow[]> & Partial<Record<'equal_content', readonly FixtureRow[]>>;
  environments: Record<SourceName, FixtureEnvironment>;
};
type QueryFixture = BasicFixture & {
  expected: FixtureResult; equalExpected: FixtureResult; program: string; textProgram: string; leftOnly: string;
};
type FixtureConnection = {run(sql: string, values?: FixtureCell[]): Promise<unknown>; closeSync(): void};
type FixtureInstance = {connect(): Promise<FixtureConnection>; closeSync(): void};
type FixtureInstallationPort = {DuckDBInstance: {create(database: string): Promise<FixtureInstance>}};
type ProviderConnection = FixtureConnection & {extractStatements(sql: string): Promise<ProviderExtracted>};
type ProviderInstance = FixtureInstance & {connect(): Promise<ProviderConnection>};
type ProviderExtracted = {prepare(index: number): Promise<ProviderPrepared>};
type ProviderPrepared = {stream(): unknown};
export type FixtureDuckDB = {
  DuckDBInstance: {create(database?: string, options?: Record<string, string>): Promise<ProviderInstance>;
    prototype: ProviderInstance};
  DuckDBConnection: {prototype: ProviderConnection};
  DuckDBExtractedStatements: {prototype: ProviderExtracted};
  DuckDBPreparedStatement: {prototype: ProviderPrepared};
};
type InstalledPaths<K extends string> = Record<SourceName, string> & Partial<Record<K, string>>;
type Provider = ReturnType<typeof observeTwoSourceProvider>;
type Installation = Awaited<ReturnType<typeof installTwoSourceFixtures>>;
type HostMode = 'local' | 'https';
type SourceVariant = 'distinct' | 'equal-content' | 'unused-right' | 'broad' | 'native-text' | 'broad-text';
type FixtureHost = {
  connect: (options: NodeConnectionOptions) => Promise<Client>;
  openInstalledRemoteHttpHost: typeof openInstalledRemoteHttpHost;
  tls: ServerOptions;
  authorization?: Readonly<Record<string, unknown>>;
};
type HostOptions = FixtureHost & {mode: HostMode; directory: string; sourceProfilePaths: SourceProfilePaths;
  hostCapacityPolicy: HostCapacityPolicy; retainedRelationOutput?: boolean};
type RetainedCase = Pick<HostOptions, 'mode' | 'directory' | 'sourceProfilePaths' | 'hostCapacityPolicy'> & {
  variant: SourceVariant; ref: RunReference; submissionRef: ReturnType<Client['newSubmission']>;
  submission: {document: string; format: 'json' | 'aql-text'};
};
type SelectionObservation = {
  status: string; selectedCandidate: string; selectionBasis: string;
  nativeSupported: boolean; broadSupported: boolean;
};

export const canonical = (value: unknown): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);

export async function loadTwoSourceFixtures(directory: string): Promise<QueryFixture> {
  const json = async (name: string) => JSON.parse(await readFile(resolve(directory, name), 'utf8'));
  return {rows: await json('database-rows.json'),
    expected: await json('two-source-join.expected.json'),
    equalExpected: await json('equal-content-join.expected.json'),
    environments: {left: await json('left.environment.json'),
      right: await json('right.environment.json')},
    program: await readFile(resolve(directory, 'two-source-join.program.json'), 'utf8'),
    textProgram: await readFile(resolve(directory, 'two-source-join.aql'), 'utf8'),
    leftOnly: await readFile(resolve(directory, 'left-only.program.json'), 'utf8')};
}

export async function installTwoSourceFixtures({root, fixture, duckdb}:
  {root: string; fixture: BasicFixture; duckdb: FixtureInstallationPort}) {
  const hostCapacityPolicy = fixture.environments.left.host_policy_profile.capacity;
  assert.deepEqual(fixture.environments.right.host_policy_profile.capacity, hostCapacityPolicy);
  await mkdir(root, {recursive: true});
  const databases: Partial<Record<DatabaseName, string>> = {};
  const profiles: Partial<Record<ProfileName, string>> = {};
  const initialJoin = fixture.initialFromJoin === true;
  const databaseNames: DatabaseName[] = initialJoin ? ['left', 'right'] : ['left', 'right', 'equal_content'];
  for (const name of databaseNames) {
    const tagged = initialJoin && name === 'right';
    const fields = tagged ? ['id', 'tag'] : ['id', 'amount'];
    const rows = fixture.rows[name];
    assert(rows);
    if (initialJoin) for (const row of rows) {
      assert.deepEqual(Object.keys(row), fields);
      assert.equal(typeof row.id, 'number'); assert.ok(Number.isFinite(row.id));
      if (tagged) assert.equal(typeof row.tag, 'string');
      else assert.ok(row.amount === null || typeof row.amount === 'number' && Number.isFinite(row.amount));
    }
    const database = databases[name] = resolve(root, `${name}.duckdb`);
    const instance = await duckdb.DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      await connection.run(tagged ? 'CREATE TABLE records(id DOUBLE, tag VARCHAR)' :
        'CREATE TABLE records(id DOUBLE, amount DOUBLE)');
      for (const row of rows) {
        await connection.run('INSERT INTO records VALUES (?, ?)', fields.map(field => row[field]));
      }
    } finally { connection.closeSync(); instance.closeSync(); }
  }
  const profileNames: [ProfileName, SourceName, DatabaseName][] = initialJoin ? [['left', 'left', 'left'], ['right', 'right', 'right']] :
    [['left', 'left', 'left'],
    ['right', 'right', 'right'], ['right_equal', 'right', 'equal_content'],
    ['right_missing', 'right', 'right'], ['left_broad', 'left', 'left'],
    ['right_broad', 'right', 'right'], ['right_missing_broad', 'right', 'right']];
  for (const [name, source, databaseName] of profileNames) {
    const environment = fixture.environments[source], database = databases[databaseName];
    assert(database);
    const view = environment.source_views[0];
    profiles[name] = resolve(root, `${name}.profile.json`);
    await writeFile(profiles[name], canonical({
      acquisitionPlanning: {policy: 'priority', priority: name.endsWith('_broad')
        ? ['broadQuery', 'nativeQuery'] : ['nativeQuery', 'broadQuery']},
    version: 'actql-installed-duckdb-source/0.1', database, schema: 'main',
      queryAliases: [{name: source + '_records',
        sourceRef: environment.schema_snapshots[0].source_ref,
        sourceViewContractCid: view.contract_cid,
        schemaContractCid: view.output.schema.cid}],
      table: name.startsWith('right_missing') ? 'missing_records' : 'records',
      sourceRef: environment.schema_snapshots[0].source_ref,
      checkEnvironmentWire: canonical(environment),
      accountConfigurationWire: canonical({version: 'actql-execution-account-config/0.1',
        account_id: `two-source-${name}`, entries: [{entry_id: 'read-own-database',
          outcome: 'allow', principal: {all: true},
          connection: {any_of: ['local-database']}, resource: {any_of: [database]},
          operation: {any_of: ['read']}, exclusions: []}]}),
    }));
  }
  assert(databases.left !== undefined && databases.right !== undefined);
  assert(profiles.left !== undefined && profiles.right !== undefined);
  return {databases: databases as InstalledPaths<DatabaseName>,
    profiles: profiles as InstalledPaths<ProfileName>, hostCapacityPolicy};
}

// Observe the real Native driver. Equal bytes cannot conceal use of the wrong
// installed database, and installing an unused source must not open it.
export function observeTwoSourceProvider(duckdb: FixtureDuckDB, databases: Readonly<Record<string, string | undefined>>) {
  const {DuckDBInstance, DuckDBPreparedStatement, DuckDBConnection,
    DuckDBExtractedStatements} = duckdb;
  const sourceDatabases = new Set(Object.values(databases));
  const original = {create: DuckDBInstance.create, connect: DuckDBInstance.prototype.connect,
    extract: DuckDBConnection.prototype.extractStatements,
    prepare: DuckDBExtractedStatements.prototype.prepare, stream: DuckDBPreparedStatement.prototype.stream};
  const instanceDatabase = new WeakMap<ProviderInstance, string | undefined>();
  const connectionDatabase = new WeakMap<ProviderConnection, string | undefined>();
  const extractedSql = new WeakMap<ProviderExtracted, string>();
  const extractedConnection = new WeakMap<ProviderExtracted, ProviderConnection>();
  const preparedSql = new WeakMap<ProviderPrepared, string | undefined>();
  const preparedConnection = new WeakMap<ProviderPrepared, ProviderConnection | undefined>();
  const sessions = new WeakMap<ProviderConnection, number>();
  let sourceIo = 0, sourceReads = 0, sourceReadSessions = 0;
  const sourceReadCommands: {session: number; database: string; sql: string | undefined}[] = [];
  const sourceProviderOpens: string[] = [];
  DuckDBInstance.create = async function(database, ...args: [options?: Record<string, string>]) {
    if (database !== undefined && sourceDatabases.has(database)) sourceProviderOpens.push(database);
    const instance = await original.create.call(this, database, ...args);
    instanceDatabase.set(instance, database); return instance;
  };
  DuckDBInstance.prototype.connect = async function(this: ProviderInstance, ...args) {
    const connection = await original.connect.apply(this, args);
    connectionDatabase.set(connection, instanceDatabase.get(this)); return connection;
  };
  DuckDBConnection.prototype.extractStatements = async function(this: ProviderConnection, sql) {
    const statements = await original.extract.call(this, sql);
    extractedSql.set(statements, sql); extractedConnection.set(statements, this); return statements;
  };
  DuckDBExtractedStatements.prototype.prepare = async function(this: ProviderExtracted, index) {
    const statement = await original.prepare.call(this, index);
    preparedSql.set(statement, extractedSql.get(this));
    preparedConnection.set(statement, extractedConnection.get(this)); return statement;
  };
  DuckDBPreparedStatement.prototype.stream = function(this: ProviderPrepared, ...args) {
    sourceIo++;
    if (/\bFROM\s+(?:"main"\.)?"records"(?=\s|$)/iu.test(preparedSql.get(this) ?? '')) {
      sourceReads++;
      const connection = preparedConnection.get(this), database = connection === undefined ? undefined : connectionDatabase.get(connection);
      if (!connection || database === undefined || !sourceDatabases.has(database)) {
        process.stderr.write(`FixtureSourceIdentityMismatch ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}\n`);
      }
      assert.ok(connection && database !== undefined && sourceDatabases.has(database),
        `source scan retains exact physical identity: ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}`);
      let session = sessions.get(connection);
      if (session === undefined) {
        session = ++sourceReadSessions;
        sessions.set(connection, session);
      }
      sourceReadCommands.push({session, database, sql: preparedSql.get(this)});
    }
    return original.stream.apply(this, args);
  };
  return {snapshot: () => ({sourceIo, sourceReads, sourceReadSessions,
    sourceReadCommands: sourceReadCommands.slice(), sourceProviderOpens: sourceProviderOpens.slice()}),
  restore() {
    DuckDBInstance.create = original.create; DuckDBInstance.prototype.connect = original.connect;
    DuckDBConnection.prototype.extractStatements = original.extract;
    DuckDBExtractedStatements.prototype.prepare = original.prepare;
    DuckDBPreparedStatement.prototype.stream = original.stream;
  }};
}

export function readTwoSourceJournal(directory: string) {
  const journal = new DatabaseSync(resolve(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
  try {
    return journal.prepare(`SELECT caller_request_id, namespace_id, authority_scope_cid,
      run_definition_cid, run_admission_evidence_json, dispatch_reserved,
      physical_start_reserved, physical_close_confirmed, pre_dispatch_failure_confirmed,
      cancellation_requested, observed_terminal_outcome FROM client_requests
      ORDER BY caller_request_id`).all().map(row => ({...row}));
  } finally { journal.close(); }
}

export function expectedTwoSourceResults(fixture: QueryFixture, variant: SourceVariant):
  NonNullable<PublicQuerySuccess['results']> & Record<string, FixtureResult> {
  return variant === 'unused-right' ? {single_source: {
    rows: [{id: 1, amount: null}, {id: 2, amount: 20},
      {id: 3, amount: 30}, {id: 3, amount: 30}],
    columns: [{name: 'id', contract: {type: 'number', nullable: false}},
      {name: 'amount', contract: {type: 'number', nullable: true}}],
  }} : {joined: {rows: variant === 'equal-content' ? fixture.equalExpected.rows : fixture.expected.rows,
    columns: fixture.expected.columns}};
}

export async function openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost,
  mode, directory, sourceProfilePaths, tls, authorization,
  hostCapacityPolicy, retainedRelationOutput = false}: HostOptions) {
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: Server | undefined;
  const installation = {directory, sourceProfilePaths, retainedRelationOutput, hostCapacityPolicy,
    ...(authorization === undefined ? {} : {authorization})};
  let options: NodeConnectionOptions = {mode: 'local', owner: 'local', durability: 'durable', installation};
  if (mode === 'https') {
    host = await openInstalledRemoteHttpHost({directory, sourceProfilePaths, authorization, hostCapacityPolicy,
      retainedRelationOutput,
      authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined});
    server = createServer(tls, host.handler);
    const listener = server;
    await new Promise<void>(resolve => listener.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    assert(address && typeof address === 'object');
    options = {mode: 'remote', durability: 'durable', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${address.port}/`};
  }
  let serverClosed = false;
  return {options, connect: () => connect(options), host,
    async close() {
      if (server && !serverClosed) {
        server.closeAllConnections();
        const listener = server;
        await new Promise(resolve => listener.close(resolve));
        serverClosed = true;
      }
      await host?.close();
    }};
}

export async function exerciseTwoSourcePublicQuery({connect, openInstalledRemoteHttpHost,
  root, fixture, installation, provider, tls, authorization}: FixtureHost & {
  root: string; fixture: QueryFixture; installation: Installation; provider: Provider;
}) {
  const retained: RetainedCase[] = [];
  for (const mode of ['local', 'https'] as const) for (const variant of [
    'distinct', 'equal-content', 'unused-right', 'broad', 'native-text', 'broad-text'] as const) {
    const broad = variant === 'broad' || variant === 'broad-text';
    const [leftProfile, rightProfile] = broad
      ? [installation.profiles.left_broad, installation.profiles.right_broad]
      : [installation.profiles.left,
        installation.profiles[variant === 'equal-content' ? 'right_equal' : 'right']];
    assert(leftProfile && rightProfile);
    const sourceProfilePaths: SourceProfilePaths = [leftProfile, rightProfile];
    const directory = resolve(root, `${mode}-${variant}-state`);
    const expectedDatabases = variant === 'unused-right' ? [installation.databases.left]
      : [installation.databases.left, installation.databases[variant === 'equal-content' ? 'equal_content' : 'right']];
    assert(expectedDatabases.every(database => typeof database === 'string'));
    const results = expectedTwoSourceResults(fixture, variant);
    const text = variant.endsWith('-text') ? fixture.textProgram
      : variant === 'unused-right' ? fixture.leftOnly : fixture.program;
    const format = variant.endsWith('-text') ? 'aql-text' : 'json';
    const observe = () => ({...provider.snapshot(), acceptedRuns: readTwoSourceJournal(directory).length});
    const before = provider.snapshot();
    const selections: (SelectionObservation | undefined)[] = [];
    const observedAuthorization = {...authorization, observe(name: string,
      detail: {acquisition?: {selection?: SelectionObservation}}) {
      if (name === 'acquisition_completed') selections.push(detail.acquisition?.selection);
    }};
    const running = await openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost,
      mode, directory, sourceProfilePaths, tls, authorization: observedAuthorization,
      hostCapacityPolicy: installation.hostCapacityPolicy});
    try {
      const checker = await running.connect();
      const check = await checker.check('SELECT 1 AS value', {kind: 'text', scope: 'bound_input', format: 'sql'});
      assert.equal(check.outcome, 'completed');
      assert.match(check.report.context_ref, /^ctx:[0-9a-f]{64}$/u);
      assert.match(check.report.inputs[0].revision, /^rev:[0-9a-f]{64}$/u);
      assert.deepEqual({...check, report: {...check.report, context_ref: '<ctx>',
        inputs: check.report.inputs.map(input => ({...input, revision: '<revision>'}))}},
        {version: 'actql-check-outcome/0.1', outcome: 'completed',
          reason_schema_cid: 'sha256:a2bf0f2824052a62a9b501094edd89888c8a5b1ce9530c5d28a6dcee33ce816f',
          outcome_schema_cid: 'sha256:12497b50d1f2a20ef355b6a3a59ae497bd8dd86ebaca33797ed47af4e2f08423',
          report: {context_ref: '<ctx>', scope: {kind: 'bound_input'},
            inputs: [{document_id: 'source', kind: 'text', revision: '<revision>', byte_length: 17}],
            verdict: 'verified', runnable: {verdict: 'yes', reasons: []},
            reasons: [], requirements: [],
            coverage: {limits: [], unresolved: []}}});
      assert.deepEqual(provider.snapshot(), before, 'plural check performs no provider I/O');
      await exercisePublicQueryInput(connect, running.options, {
        requestPrefix: `${mode}-${variant}`, observe, refusals: [],
        successes: [{name: 'two-source-join', text, format, results,
          sourceReadSessionCount: expectedDatabases.length}],
        persistSubmission: ({submissionRef}) => writeFile(resolve(directory, 'submission-ref.json'),
          JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600}),
        completedCase: item => retained.push({mode, variant, directory, sourceProfilePaths,
          hostCapacityPolicy: installation.hostCapacityPolicy,
          ref: item.ref, submissionRef: item.submissionRef,
          submission: {document: text, format}}),
      });
      const commands = provider.snapshot().sourceReadCommands.slice(before.sourceReadCommands.length);
      const opens = provider.snapshot().sourceProviderOpens.slice(before.sourceProviderOpens.length);
      assert.deepEqual([...new Set(commands.map(command => command.database))].sort(), [...expectedDatabases].sort());
      for (const database of expectedDatabases) {
        assert.equal(new Set(commands.filter(command => command.database === database).map(command => command.session)).size, 1);
      }
      assert.ok(opens.every(database => expectedDatabases.includes(database)), 'unused source performs zero provider opens');
      assert.equal(selections.length, expectedDatabases.length);
      for (const selected of selections) {
        assert(selected);
        assert.equal(selected.status, 'selected');
        assert.equal(selected.selectedCandidate, broad ? 'broadQuery' : 'nativeQuery');
        assert.equal(selected.selectionBasis, 'explicitPriority');
        assert.ok(selected.nativeSupported && selected.broadSupported,
          'the common owner reports both eligible candidates before explicit priority');
      }
    } finally { await running.close(); }
  }
  assert.equal(retained.length, 12);
  return retained;
}

export async function verifyTwoSourceRetained({connect, openInstalledRemoteHttpHost,
  fixture, retained, provider, tls, authorization}: FixtureHost & {
    fixture: QueryFixture; retained: readonly RetainedCase[]; provider: Provider;
}) {
  assert.deepEqual(provider.snapshot().sourceProviderOpens, []);
  const readerClosures = [];
  for (const item of retained) {
    const before = readTwoSourceJournal(item.directory);
    const running = await openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost, tls, authorization, ...item});
    const client = await running.connect();
    try {
      assert.deepEqual(JSON.parse(await readFile(resolve(item.directory, 'submission-ref.json'), 'utf8')),
        item.submissionRef, 'fresh-process restoration uses the custody saved before first send');
      const attached = await client.attach(item.ref);
      assert.equal((await attached.status()).status, 'succeeded');
      for (const [name, result] of Object.entries(expectedTwoSourceResults(fixture, item.variant))) {
        assert.deepEqual(await attached.result(name).all(), result.rows);
        assert.deepEqual((await attached.result(name).describe()).columns, result.columns);
        const reader = attached.result(name).rows();
        assert.deepEqual(await Array.fromAsync(reader), result.rows);
        assert.equal(reader.state(), 'complete');
        if (item.variant === 'distinct' || item.variant === 'broad-text') {
          // One public consumer closes after a prefix while another consumer
          // of the same durable Named Result must still receive every row.
          assert.ok(result.rows.length > 1, 'the independent fixture has a remaining suffix');
          const prefix = attached.result(name).rows();
          const continuing = attached.result(name).rows();
          const prefixIterator = prefix[Symbol.asyncIterator]();
          const continuingIterator = continuing[Symbol.asyncIterator]();
          assert.notEqual(prefix.attemptId, continuing.attemptId);
          try {
            assert.deepEqual(await prefixIterator.next(), {value: result.rows[0], done: false});
            assert.deepEqual(await continuingIterator.next(), {value: result.rows[0], done: false});
            await prefixIterator.return!();
            assert.equal(prefix.state(), 'prefix');
            assert.equal(prefix.rowsYielded(), 1);
            assert.equal(typeof Reflect.get(continuingIterator, Symbol.asyncIterator), 'function');
            const remaining = continuingIterator as AsyncIterableIterator<DynamicRow>;
            assert.deepEqual(await Array.fromAsync(remaining), result.rows.slice(1));
            assert.equal(continuing.state(), 'complete');
            assert.equal(continuing.rowsYielded(), result.rows.length);
            assert.deepEqual(await attached.result(name).all(), result.rows,
              'a new consumer still sees the complete independent Result');
            assert.deepEqual((await attached.result(name).describe()).columns, result.columns);
            assert.equal((await attached.status()).status, 'succeeded');
            const observation = {mode: item.mode, variant: item.variant,
              ref: item.ref, submissionRef: item.submissionRef, result: name,
              closedReader: {attemptId: prefix.attemptId, state: prefix.state(),
                rowsYielded: prefix.rowsYielded()},
              continuingReader: {attemptId: continuing.attemptId, state: continuing.state(),
                rowsYielded: continuing.rowsYielded()}};
            readerClosures.push(observation);
            console.log('packed two-source reader-close acceptance ' + JSON.stringify(observation));
          } finally {
            try { await prefixIterator.return!(); }
            finally { await continuingIterator.return!(); }
          }
        }
      }
      const lookup = await client.lookupSubmission(item.submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, item.submissionRef);
      assert.deepEqual(lookup.admission.ref, item.ref);
      assert.equal(typeof item.submission.document, 'string');
      assert.ok(['json', 'aql-text'].includes(item.submission.format));
      const resent = await client.startSource(item.submission.document,
        {format: item.submission.format, submissionRef: item.submissionRef});
      assert.deepEqual(resent.ref, item.ref);
      assert.equal((await resent.status()).status, 'succeeded');
      assert.deepEqual(readTwoSourceJournal(item.directory), before, 'retained access adds no admission or physical transition');
      assert.deepEqual(provider.snapshot().sourceProviderOpens, [], 'fresh-process Result access never opens a source');
      assert.equal(provider.snapshot().sourceIo, 0, 'fresh-process Result access does not execute provider SQL');
    } finally { client.close(); await running.close(); }
  }
  assert.equal(readerClosures.length, 4, 'Native JSON and Broad text each cover Local and HTTPS');
  return readerClosures;
}
