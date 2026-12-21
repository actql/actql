// One public acceptance implementation for source tests and the pack-once
// consumer. Callers supply ordinary public entry points, never a replacement
// compiler, source provider, acquisition implementation or expected output.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync} from 'node:fs';
import {mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {basename, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import {exercisePublicQueryInput, observeSiblingResultReaders, observeTwoSourceProvider} from './public-query-input.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import type {FixtureConnection, PublicQuerySuccess} from './public-query-input.mjs';
import type {Server, ServerOptions} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {Client, EmbeddedLocalOptions, NodeConnectionOptions, RunReference} from '@actql/node';
import type {HostInstallation} from '../../packages/local-node/index.d.ts';
import type {openInstalledRemoteHttpHost as openRemote} from '../../adapters/host-node/embedded-local.mjs';
import type {AdoptedDuckDbSources} from './native-duckdb-query-adoption.mjs';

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
  checkedEnvironment: NonNullable<AdoptedDuckDbSources['checkedEnvironment']>;
};
type Databases = Record<string, string>;
type Installation = {databases: Databases; profiles: Record<string, string>;
  hostCapacityPolicy: Environment['host_policy_profile']['capacity']};
type FixtureInstaller = {DuckDBInstance: {create(database?: string): Promise<{
  connect(): Promise<FixtureConnection>; closeSync(): void;
}>}};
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
type Retained = Pick<OpenInput, 'mode' | 'directory'> & {
  databases: Databases;
  variant: string; ref: RunReference; submissionRef: ReturnType<Client['newSubmission']>;
  submission: {document: string; format: 'json' | 'aql-text'};
  payload?: Awaited<ReturnType<typeof readJoinedPayload>>;
};
type AdoptedInputs = Pick<HostInputs, 'connect' | 'tls'> & {
  duckdb: Parameters<typeof observeTwoSourceProvider>[0]; fixture: TwoSourceFixture;
};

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
    checkedEnvironment: await json('two-source.environment.json'),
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

export {observeTwoSourceProvider};

type ObservedRun = {
  caller_request_id: string;
  run_definition_cid: string;
  dispatch_reserved: number;
  physical_start_reserved: number;
  physical_close_confirmed: number;
  observed_terminal_outcome: string | null;
  publication_policy_originals?: string | null;
  source_acquisition_original?: string;
};

export function readTwoSourceJournal(directory: string, {includeResultPolicy = false} = {}): ObservedRun[] {
  const combinedPath = resolve(directory, 'state/client.sqlite3');
  if (!existsSync(combinedPath)) return [];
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

type CommittedSourceEvidence = {
  source_ref: string; source_contract_cid: string; source_evidence_cid: string; snapshot_ref: string;
  input_logical_cid: string; schema_evidence_cid: string; completeness: string;
};

export function readCommittedRunSourceEvidence(directory: string, definitionCid: string,
    databasePaths: readonly string[]): CommittedSourceEvidence[] {
  const journal = new DatabaseSync(resolve(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const published = journal.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.run_receipt_cid') AS cid
      FROM actql_records WHERE namespace = 'publication_contract'
        AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-public-index-entry/0.1'
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`).all(definitionCid);
    assert.equal(published.length, 1, 'exactly one published original Run receipt');
    const original = journal.prepare(`SELECT CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?`).get(published[0].cid);
    assert(typeof original?.wire === 'string');
    for (const database of databasePaths) {
      assert(!original.wire.includes(database), 'the published Source evidence omits the physical path');
      assert(!original.wire.toLowerCase().includes(Buffer.from(database).toString('hex')),
        'the published Source evidence omits the hex-encoded physical path');
    }
    const receipt: {receipt_identity_cid: string; source_evidence: CommittedSourceEvidence[];
      source_evidence_cids: string[]} = JSON.parse(original.wire);
    assert.equal(receipt.receipt_identity_cid, published[0].cid);
    assert.deepEqual(receipt.source_evidence.map(evidence => evidence.source_evidence_cid), receipt.source_evidence_cids);
    return receipt.source_evidence;
  } finally {journal.close();}
}

async function readJoinedPayload(directory: string, ref: RunReference) {
  const journal = new DatabaseSync(resolve(directory, 'state/client.sqlite3'), {readOnly: true});
  let binding: {durable_result_binding_cid: string; material_generation_cid: string;
    byte_count: number; physical_sha256: string};
  try {
    const entries = journal.prepare(`SELECT CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = 'publication_contract'
        AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-durable-result-binding/0.1'
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`).all(ref.runDefinitionCid);
    assert.equal(entries.length, 1, 'one durable payload for the original Named Result');
    binding = JSON.parse(String(entries[0].wire));
  } finally {journal.close();}
  const generation = binding.material_generation_cid;
  assert.match(generation, /^sha256:[0-9a-f]{64}$/u);
  const file = await readFile(resolve(directory, 'results', 'payload-' + generation.slice(7)));
  assert(file.length > 0);
  assert.equal(file.length, binding.byte_count);
  assert.equal(createHash('sha256').update(file).digest('hex'), binding.physical_sha256);
  return {binding: binding.durable_result_binding_cid, generation, bytes: file.length, digest: binding.physical_sha256};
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

export async function adoptTwoSourceFixture({directory, mode, fixture, installation, duckdbPackage,
  broad = false, equalContent = false, sharedDatabase = false, cancellation = false, resultNames}: {
  directory: string; mode: Mode; fixture: TwoSourceFixture; installation: Installation; duckdbPackage: string;
  broad?: boolean; equalContent?: boolean; sharedDatabase?: boolean; cancellation?: boolean; resultNames: string[];
}) {
  const adopter = process.env.ACTQL_TEST_QUERY_DUCKDB_ADOPTER ??
    fileURLToPath(new URL('./native-duckdb-query-adoption.mjs', import.meta.url));
  const source = (side: 'left' | 'right', database: string): AdoptedDuckDbSources['sources'][number] => ({
    database, schema: 'main', table: 'records', alias: side + '_records',
    sourceRef: fixture.environments[side].schema_snapshots[0].source_ref,
    acquisitionPlanning: {policy: 'priority',
      priority: broad ? ['broadQuery', 'nativeQuery'] : ['nativeQuery', 'broadQuery']},
  });
  const rightDatabase = installation.databases[sharedDatabase ? 'left' : equalContent ? 'equal_content' : 'right'];
  const sources = [source('left', installation.databases.left), source('right', rightDatabase)] as const;
  // Preserve the Host capacity and use the shared default for search revisions.
  const request: AdoptedDuckDbSources = {directory, sources, checkedEnvironment: fixture.checkedEnvironment,
    capacity: installation.hostCapacityPolicy, searchRevisions: 10, resultNames, cancellation,
    configuredHttps: mode === 'https'};
  execFileSync(process.execPath, [adopter, JSON.stringify(request), duckdbPackage], {timeout: 30_000});
  return {
    left: await realpath(resolve(directory, basename(sources[0].database))),
    right: await realpath(resolve(directory, basename(sources[1].database))),
  };
}

export async function exerciseTwoSourcePublicQuery({connect, root, fixture, installation, duckdb, duckdbPackage, tls}: AdoptedInputs & {
  root: string; installation: Installation; duckdbPackage: string;
}) {
  const retained: Retained[] = [];
  const cases = [];
  for (const mode of ['local', 'https'] as const) for (const variant of [
    'distinct', 'equal-content', 'unused-right', 'broad', 'native-text', 'broad-text']) {
    const broad = variant === 'broad' || variant === 'broad-text';
    const directory = resolve(root, `${mode}-${variant}-state`);
    const results = expectedTwoSourceResults(fixture, variant);
    const databases = await adoptTwoSourceFixture({directory, mode, fixture, installation, duckdbPackage,
      broad, equalContent: variant === 'equal-content', resultNames: Object.keys(results)});
    cases.push({mode, variant, broad, directory, databases, results});
  }
  const provider = observeTwoSourceProvider(duckdb, observedDatabases(cases));
  try {
    for (const {mode, variant, broad, directory, databases, results} of cases) {
      const expectedDatabases = variant === 'unused-right' ? [databases.left] : Object.values(databases);
      const text = variant.endsWith('-text') ? fixture.textProgram
        : variant === 'unused-right' ? fixture.leftOnly : fixture.program;
      const format = variant.endsWith('-text') ? 'aql-text' : 'json';
      const observe = () => ({...provider.snapshot(), acceptedRuns: readTwoSourceJournal(directory).length});
      const before = provider.snapshot();
      const transport = mode === 'local' ? {mode} as const : {mode: 'remote', tls} as const;
      await withPackedAdoptedHost({...transport, directory, realization: 'duckdb-acquired'}, async options => {
        const checker = await connect(options);
        const check = await checker.check('SELECT 1 AS value', {kind: 'text', scope: 'bound_input', format: 'sql'})
          .finally(() => checker.close());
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
        await exercisePublicQueryInput(connect, options, {
          requestPrefix: `${mode}-${variant}`, observe, refusals: [],
          successes: [{name: 'two-source-join', text, format, results,
            sourceReadSessionCount: expectedDatabases.length}],
          persistSubmission: ({submissionRef}) => writeFile(resolve(directory, 'submission-ref.json'),
            JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600}),
          async completedCase(item) {
            const payload = variant === 'distinct' ? await readJoinedPayload(directory, item.ref) : undefined;
            retained.push({mode, variant, directory, databases,
              ref: item.ref, submissionRef: item.submissionRef,
              submission: {document: text, format}, payload});
          },
        });
        const commands = provider.snapshot().sourceReadCommands.slice(before.sourceReadCommands.length);
        const opens = provider.snapshot().sourceProviderOpens.slice(before.sourceProviderOpens.length);
        assert.deepEqual([...new Set(commands.map(command => command.database))].sort(), [...expectedDatabases].sort());
        for (const database of expectedDatabases) {
          assert.equal(new Set(commands.filter(command => command.database === database).map(command => command.session)).size, 1);
        }
        assert.ok(opens.every(database => expectedDatabases.includes(database)), 'unused source performs zero provider opens');
        for (const command of commands) {
          assert(typeof command.sql === 'string', 'each physical read reports its SQL');
          assert.equal(/\bWHERE\b/iu.test(command.sql), !broad,
            'Native executes the predicate in DuckDB and Broad leaves it to the common Host');
        }
        const original = retained.at(-1);
        assert(original);
        const evidence = readCommittedRunSourceEvidence(directory, original.ref.runDefinitionCid, Object.values(databases));
        assert.deepEqual(evidence.map(item => item.source_ref).sort(),
          (variant === 'unused-right' ? ['left'] : ['left', 'right'])
            .map(side => fixture.environments[side].schema_snapshots[0].source_ref).sort());
        assert.equal(new Set(evidence.map(item => item.source_evidence_cid)).size, expectedDatabases.length);
      });
    }
    assert.equal(retained.length, 12);
    return {retained, provider: provider.snapshot()};
  } finally { provider.restore(); }
}

function observedDatabases(cases: readonly Pick<Retained, 'directory' | 'databases'>[]) {
  return Object.fromEntries(cases.flatMap(({directory, databases}) =>
    Object.entries(databases).map(([name, path]) => [`${directory}/${name}`, path])));
}

export async function verifyTwoSourceRetained({connect, fixture, retained, duckdb, tls}: AdoptedInputs & {
  retained: readonly Retained[];
}) {
  const provider = observeTwoSourceProvider(duckdb, observedDatabases(retained));
  try {
    assert.deepEqual(provider.snapshot().sourceProviderOpens, []);
    const readerClosures: (Awaited<ReturnType<typeof observeSiblingResultReaders>> &
      Pick<Retained, 'mode' | 'variant' | 'ref' | 'submissionRef'> & {result: string})[] = [];
    for (const item of retained) {
      const before = readTwoSourceJournal(item.directory);
      const transport = item.mode === 'local' ? {mode: item.mode} as const : {mode: 'remote', tls} as const;
      await withPackedAdoptedHost({...transport, directory: item.directory, realization: 'duckdb-acquired'}, async options => {
        const client = await connect(options);
        try {
          assert.deepEqual(JSON.parse(await readFile(resolve(item.directory, 'submission-ref.json'), 'utf8')),
            item.submissionRef, 'fresh-process restoration uses the custody saved before first send');
          const attached = await client.attach(item.ref);
          assert.equal((await attached.status()).status, 'succeeded');
          if (item.variant === 'distinct') {
            assert.ok(item.payload, 'the first process retained a sealed payload');
            assert.deepEqual(await readJoinedPayload(item.directory, item.ref), item.payload);
          }
          for (const [name, result] of Object.entries(expectedTwoSourceResults(fixture, item.variant))) {
            assert.deepEqual(await attached.result(name).all(), result.rows);
            assert.deepEqual((await attached.result(name).describe()).columns, result.columns);
            const reader = attached.result(name).rows();
            assert.deepEqual(await Array.fromAsync(reader), result.rows);
            assert.equal(reader.state(), 'complete');
            if (item.variant === 'distinct' || item.variant === 'broad-text') {
              // One public consumer closes after a prefix while another consumer
              // of the same durable Named Result must still receive every row.
              const observations = await observeSiblingResultReaders(assert, attached.result(name), result.rows);
              assert.deepEqual((await attached.result(name).describe()).columns, result.columns);
              assert.equal((await attached.status()).status, 'succeeded');
              const observation = {mode: item.mode, variant: item.variant, ref: item.ref,
                submissionRef: item.submissionRef, result: name, ...observations};
              readerClosures.push(observation);
              console.log('packed two-source reader-close acceptance ' + JSON.stringify(observation));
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
        } finally { await client.close(); }
      });
    }
    assert.equal(readerClosures.length, 4, 'Native JSON and Broad text each cover Local and HTTPS');
    return {readerClosures, provider: provider.snapshot()};
  } finally { provider.restore(); }
}
