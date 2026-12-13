// One public acceptance implementation for source tests and the pack-once
// consumer. Callers supply ordinary public entry points, never a replacement
// compiler, source provider, acquisition implementation or expected output.
import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {exercisePublicQueryInput} from './public-query-input.mjs';
import type {PublicQuerySuccess} from './public-query-input.mjs';
import type {Server, ServerOptions} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {Client, DynamicRow, EmbeddedLocalOptions, NodeConnectionOptions, RunReference} from '@actql/node';
import type {HostInstallation} from '../../packages/local-node/index.d.ts';
import type {openInstalledRemoteHttpHost as openRemote} from '../../adapters/host-node/embedded-local.mjs';

type FixtureRow = Record<string, string | number | null>;
type ExpectedResult = {rows: readonly unknown[]; columns: NonNullable<PublicQuerySuccess['columns']>};
type Environment = {
  host_policy_profile: {capacity: NonNullable<HostInstallation['hostCapacityPolicy']>};
  schema_snapshots: {source_ref: string}[];
  source_views: {contract_cid: string; output: {schema: {cid: string}}}[];
};
type InstallationFixture = {
  rows: Record<string, readonly FixtureRow[]>; environments: Record<string, Environment>;
  initialFromJoin?: boolean;
};
type TwoSourceFixture = InstallationFixture & {
  expected: ExpectedResult; equalExpected: ExpectedResult; program: string; textProgram: string; leftOnly: string;
};
type Databases = Record<string, string>;
type Installation = {databases: Databases; profiles: Record<string, string>;
  hostCapacityPolicy: Environment['host_policy_profile']['capacity']};
type FixtureConnection = {
  run(sql: string, values?: (string | number | null)[]): Promise<unknown>;
  closeSync(): void;
};
type FixtureInstaller = {DuckDBInstance: {create(database?: string): Promise<{
  connect(): Promise<FixtureConnection>; closeSync(): void;
}>}};
type NativeStatement = {stream(...args: unknown[]): unknown};
type Extracted = {prepare(index: number): Promise<NativeStatement>};
type NativeConnection = FixtureConnection & {extractStatements(sql: string): Promise<Extracted>};
type NativeInstance = {connect(): Promise<NativeConnection>; closeSync(): void};
type NativeDuckDB = {
  DuckDBInstance: {create(database?: string, ...rest: unknown[]): Promise<NativeInstance>; prototype: NativeInstance};
  DuckDBConnection: {prototype: NativeConnection};
  DuckDBExtractedStatements: {prototype: Extracted};
  DuckDBPreparedStatement: {prototype: NativeStatement};
};
type Mode = 'local' | 'https';
type HostInputs = {
  connect(options: NodeConnectionOptions): Promise<Client>;
  openInstalledRemoteHttpHost: typeof openRemote;
  tls: ServerOptions; authorization?: HostInstallation['authorization'];
};

type FixtureLocalOptions = EmbeddedLocalOptions & {
  installation: NonNullable<EmbeddedLocalOptions['installation']> & {retainedRelationOutput: boolean};
};
type OpenInput = HostInputs & {
  mode: Mode; directory: string;
  hostCapacityPolicy: Installation['hostCapacityPolicy']; retainedRelationOutput?: boolean;
} & ({sourceProfilePaths: NonNullable<HostInstallation['sourceProfilePaths']>; sourceProfilePath?: undefined} |
  {sourceProfilePath: string; sourceProfilePaths?: undefined});
type Retained = Pick<OpenInput, 'mode' | 'directory' | 'hostCapacityPolicy'> & {
  sourceProfilePaths: NonNullable<OpenInput['sourceProfilePaths']>;
  variant: string; ref: RunReference; submissionRef: ReturnType<Client['newSubmission']>;
  submission: {document: string; format: 'json' | 'aql-text'};
};
type SourceReadCommand = {session: number | undefined; database: string; sql: string | undefined};
type ObserveSelection = {status: unknown; selectedCandidate: unknown; selectionBasis: unknown;
  nativeSupported: unknown; broadSupported: unknown};

export const canonical = (value: unknown): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);

export async function loadTwoSourceFixtures(directory: string): Promise<TwoSourceFixture> {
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

export async function installTwoSourceFixtures({root, fixture, duckdb}: {
    root: string; fixture: InstallationFixture; duckdb: FixtureInstaller;
  }): Promise<Installation> {
  const hostCapacityPolicy = fixture.environments.left.host_policy_profile.capacity;
  assert.deepEqual(fixture.environments.right.host_policy_profile.capacity, hostCapacityPolicy);
  await mkdir(root, {recursive: true});
  const databases: Databases = {}, profiles: Record<string, string> = {};
  const initialJoin = fixture.initialFromJoin === true;
  const databaseNames = initialJoin ? ['left', 'right'] : ['left', 'right', 'equal_content'];
  for (const name of databaseNames) {
    const tagged = initialJoin && name === 'right';
    const fields = tagged ? ['id', 'tag'] : ['id', 'amount'];
    if (initialJoin) for (const row of fixture.rows[name]) {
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
      for (const row of fixture.rows[name]) {
        await connection.run('INSERT INTO records VALUES (?, ?)', fields.map(field => row[field]));
      }
    } finally { connection.closeSync(); instance.closeSync(); }
  }
  const profileNames = initialJoin ? [['left', 'left', 'left'], ['right', 'right', 'right']] :
    [['left', 'left', 'left'],
    ['right', 'right', 'right'], ['right_equal', 'right', 'equal_content'],
    ['right_missing', 'right', 'right'], ['left_broad', 'left', 'left'],
    ['right_broad', 'right', 'right'], ['right_missing_broad', 'right', 'right']];
  for (const [name, source, databaseName] of profileNames) {
    const environment = fixture.environments[source], database = databases[databaseName];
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
  return {databases, profiles, hostCapacityPolicy};
}

// Observe the real Native driver. Equal bytes cannot conceal use of the wrong
// installed database, and installing an unused source must not open it.
export function observeTwoSourceProvider(duckdb: NativeDuckDB, databases: Databases,
  beforeRead?: (command: SourceReadCommand) => Promise<void>) {
  const {DuckDBInstance, DuckDBPreparedStatement, DuckDBConnection,
    DuckDBExtractedStatements} = duckdb;
  const sourceDatabases = new Set(Object.values(databases));
  const original = {create: DuckDBInstance.create, connect: DuckDBInstance.prototype.connect,
    extract: DuckDBConnection.prototype.extractStatements,
    prepare: DuckDBExtractedStatements.prototype.prepare, stream: DuckDBPreparedStatement.prototype.stream};
  const instanceDatabase = new WeakMap<NativeInstance, string | undefined>(),
    connectionDatabase = new WeakMap<NativeConnection, string | undefined>();
  const extractedSql = new WeakMap<Extracted, string>(), extractedConnection = new WeakMap<Extracted, NativeConnection>();
  const preparedSql = new WeakMap<NativeStatement, string | undefined>(),
    preparedConnection = new WeakMap<NativeStatement, NativeConnection | undefined>(),
    sessions = new WeakMap<NativeConnection, number>();
  let sourceIo = 0, sourceReads = 0, sourceReadSessions = 0;
  const sourceReadCommands: SourceReadCommand[] = [],
    sourceProviderOpens: string[] = [];
  DuckDBInstance.create = async function(database?: string, ...rest: unknown[]) {
    if (sourceDatabases.has(database!)) sourceProviderOpens.push(database!);
    const instance: NativeInstance = await Reflect.apply(original.create, this, [database, ...rest]);
    instanceDatabase.set(instance, database); return instance;
  };
  DuckDBInstance.prototype.connect = async function(...args: Parameters<typeof original.connect>) {
    const connection: NativeConnection = await Reflect.apply(original.connect, this, args);
    connectionDatabase.set(connection, instanceDatabase.get(this)); return connection;
  };
  DuckDBConnection.prototype.extractStatements = async function(sql: string) {
    const statements: Extracted = await Reflect.apply(original.extract, this, [sql]);
    extractedSql.set(statements, sql); extractedConnection.set(statements, this); return statements;
  };
  DuckDBExtractedStatements.prototype.prepare = async function(index: number) {
    const statement: NativeStatement = await Reflect.apply(original.prepare, this, [index]);
    preparedSql.set(statement, extractedSql.get(this));
    preparedConnection.set(statement, extractedConnection.get(this)); return statement;
  };
  DuckDBPreparedStatement.prototype.stream = function(...args: Parameters<typeof original.stream>) {
    sourceIo++;
    if (/\bFROM\s+(?:"main"\.)?"records"(?=\s|$)/iu.test(preparedSql.get(this) ?? '')) {
      sourceReads++;
      const connection = preparedConnection.get(this), database = connectionDatabase.get(connection!);
      if (!connection || !sourceDatabases.has(database!)) {
        process.stderr.write(`FixtureSourceIdentityMismatch ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}\n`);
      }
      assert.ok(connection && sourceDatabases.has(database!),
        `source scan retains exact physical identity: ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}`);
      if (!sessions.has(connection)) sessions.set(connection, ++sourceReadSessions);
      const command = {session: sessions.get(connection), database, sql: preparedSql.get(this)} as SourceReadCommand;
      sourceReadCommands.push(command);
      if (beforeRead !== undefined) {
        return beforeRead(command).then(() => Reflect.apply(original.stream, this, args));
      }
    }
    return Reflect.apply(original.stream, this, args);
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

type ObservedRun = {
  caller_request_id: string;
  run_definition_cid: string;
  dispatch_reserved: number;
  physical_start_reserved: number;
  physical_close_confirmed: number;
  observed_terminal_outcome: string | null;
  run_admission_evidence_json?: string;
  publication_policy_originals?: string | null;
  source_acquisition_original?: string;
};

export function readTwoSourceJournal(directory: string, {includeResultPolicy = false} = {}): ObservedRun[] {
  const combinedPath = resolve(directory, 'state/client.sqlite3');
  if (existsSync(combinedPath)) {
    const journal = new DatabaseSync(combinedPath, {readOnly: true});
    try {
      const read = journal.prepare('SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?');
      const wire = (row: {body: unknown} | undefined) => row === undefined
        ? undefined : Buffer.from(row.body as Uint8Array).toString('utf8');
      return journal.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ? ORDER BY record_key')
        .all('client_runs').map(row => {
          const run = JSON.parse(wire(row as {body: unknown})!);
          const request = JSON.parse(run.request);
          const definition = JSON.parse(run.run_definition);
          const submissionWire = wire(read.get('client_submitted_intents', request.caller_request_id) as {body: unknown} | undefined);
          assert.ok(submissionWire, 'the accepted Run retains its Submission');
          const submission = JSON.parse(submissionWire);
          const state = typeof submission.run_state_key === 'string' ? JSON.parse(submission.run_state_key) : null;
          const original = wire(read.get('client_source_acquisition_originals',
            `${row.record_key}:${definition.run_definition_cid}`) as {body: unknown} | undefined);
          return {
            caller_request_id: request.caller_request_id,
            run_definition_cid: definition.run_definition_cid,
            dispatch_reserved: Number(run.dispatch_reserved),
            physical_start_reserved: Number(run.physical_start_claimed),
            physical_close_confirmed: Number(state?.control?.physical_stop === 'confirmed'),
            observed_terminal_outcome: ['succeeded', 'failed', 'cancelled'].includes(state?.status) ? state.status : null,
            ...(includeResultPolicy ? {publication_policy_originals: run.publication_policy_originals ?? null} : {}),
            ...(original === undefined ? {} : {source_acquisition_original: original}),
          };
        }).sort((left, right) => left.caller_request_id.localeCompare(right.caller_request_id));
    } finally {journal.close();}
  }
  const legacyPath = resolve(directory, 'requests/client-requests.sqlite3');
  if (!existsSync(legacyPath)) return [];
  const journal = new DatabaseSync(legacyPath, {readOnly: true});
  try {
    return journal.prepare(`SELECT caller_request_id, namespace_id, authority_scope_cid,
      run_definition_cid, run_admission_evidence_json, dispatch_reserved,
      physical_start_reserved, physical_close_confirmed, pre_dispatch_failure_confirmed,
      cancellation_requested, observed_terminal_outcome FROM client_requests
      ORDER BY caller_request_id`).all().map(row => ({...row})) as ObservedRun[];
  } finally { journal.close(); }
}

export function expectedTwoSourceResults(fixture: Pick<TwoSourceFixture, 'expected' | 'equalExpected'>,
    variant: string): Record<string, ExpectedResult> {
  return variant === 'unused-right' ? {single_source: {
    rows: [{id: 1, amount: null}, {id: 2, amount: 20},
      {id: 3, amount: 30}, {id: 3, amount: 30}],
    columns: [{name: 'id', contract: {type: 'number', nullable: false}},
      {name: 'amount', contract: {type: 'number', nullable: true}}],
  }} : {joined: {rows: variant === 'equal-content' ? fixture.equalExpected.rows : fixture.expected.rows,
    columns: fixture.expected.columns}};
}

export async function openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost,
  mode, directory, sourceProfilePath, sourceProfilePaths, tls, authorization,
  hostCapacityPolicy, retainedRelationOutput = false}: OpenInput) {
  let host: Awaited<ReturnType<typeof openRemote>> | undefined, server: Server | undefined;
  const profiles = sourceProfilePath === undefined ? {sourceProfilePaths} : {sourceProfilePath};
  let options: NodeConnectionOptions = {mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, ...profiles, retainedRelationOutput, hostCapacityPolicy,
      ...(authorization === undefined ? {} : {authorization})}} as FixtureLocalOptions;
  if (mode === 'https') {
    host = await openInstalledRemoteHttpHost({directory, ...profiles, authorization, hostCapacityPolicy,
      retainedRelationOutput,
      authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined});
    server = createServer(tls, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    options = {mode: 'remote', durability: 'durable', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`};
  }
  let serverClosed = false;
  return {options, connect: () => connect(options), host,
    async close() {
      if (server && !serverClosed) {
        server.closeAllConnections();
        await new Promise<Error | undefined>(resolve => server!.close(resolve));
        serverClosed = true;
      }
      await host?.close();
    }};
}

export async function exerciseTwoSourcePublicQuery({connect, openInstalledRemoteHttpHost,
  root, fixture, installation, provider, tls, authorization}: HostInputs & {
    root: string; fixture: TwoSourceFixture; installation: Installation; provider: ReturnType<typeof observeTwoSourceProvider>;
  }) {
  const retained: Retained[] = [];
  for (const mode of ['local', 'https'] as const) for (const variant of [
    'distinct', 'equal-content', 'unused-right', 'broad', 'native-text', 'broad-text']) {
    const broad = variant === 'broad' || variant === 'broad-text';
    const sourceProfilePaths: OpenInput['sourceProfilePaths'] = broad
      ? [installation.profiles.left_broad, installation.profiles.right_broad]
      : [installation.profiles.left,
        installation.profiles[variant === 'equal-content' ? 'right_equal' : 'right']];
    const directory = resolve(root, `${mode}-${variant}-state`);
    const expectedDatabases = variant === 'unused-right' ? [installation.databases.left]
      : [installation.databases.left, installation.databases[variant === 'equal-content' ? 'equal_content' : 'right']];
    const results = expectedTwoSourceResults(fixture, variant);
    const text = variant.endsWith('-text') ? fixture.textProgram
      : variant === 'unused-right' ? fixture.leftOnly : fixture.program;
    const format = variant.endsWith('-text') ? 'aql-text' : 'json';
    const observe = () => ({...provider.snapshot(), acceptedRuns: readTwoSourceJournal(directory).length});
    const before = provider.snapshot();
    const selections: ObserveSelection[] = [];
    const observedAuthorization = {...authorization, observe(name: string, detail: {acquisition?: {selection?: ObserveSelection}}) {
      if (name === 'acquisition_completed') selections.push(detail.acquisition?.selection!);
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
          reason_schema_cid: 'sha256:b76465d38c3fdd2a24ad3c42a5ad04e9aa5fcad23dd2d834019c3d04d7d060f4',
          outcome_schema_cid: 'sha256:cc69bc07407ad96d74916e2c51f74ddddda24e60a267bccd2f13fcc3d56eb463',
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
  fixture, retained, provider, tls, authorization}: HostInputs & {
    fixture: TwoSourceFixture; retained: readonly Retained[]; provider: ReturnType<typeof observeTwoSourceProvider>;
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
            assert.deepEqual(await Array.fromAsync(continuingIterator as AsyncIterator<DynamicRow> & AsyncIterable<DynamicRow>), result.rows.slice(1));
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
