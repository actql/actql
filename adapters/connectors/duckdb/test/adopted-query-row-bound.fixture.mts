import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, readFile, rename, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {observeTwoSourceProvider} from '../../../../scripts/fixtures/public-query-input.mjs';
import {inspectNativeLocalSourceFixture} from '../../../../scripts/test-native-local-source-result.mjs';

const rowCount = 1001;
const sourceRows = 1100;
const sourceCells = 2200;
const sourceNodes = 4096;

const readColdQuery = String.raw`
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {connect} from '@actql/node';

const [directory, handoff, observerUrl] = process.argv.slice(1);
const original = JSON.parse(await readFile(handoff, 'utf8'));
const {observeTwoSourceProvider} = await import(observerUrl);
const requireInstalled = createRequire(import.meta.resolve('@actql/local-node'));
const physical = observeTwoSourceProvider(requireInstalled('@duckdb/node-api'),
  {source: join(directory, 'records.duckdb')});
let starts = 0;
try {
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {observe(name) {
      if (name === 'physical_start_reserved') starts++;
    }}}});
  try {
    const lookup = await client.lookupSubmission(original.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, original.submissionRef);
    assert.deepEqual(lookup.admission.ref, original.ref);
    const run = await client.attach(lookup.admission.ref);
    const state = await run.status();
    assert.equal(state.run_id, original.runId);
    assert.equal(state.status, 'succeeded');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await run.result('answer').all({maxRows: original.rows.length}), original.rows);
  } finally {
    await client.close();
  }
  const provider = physical.snapshot();
  assert.equal(starts, 0);
  assert.equal(provider.sourceIo, 0);
  assert.deepEqual(provider.sourceProviderOpens, []);
  console.log(JSON.stringify({pid: process.pid, runId: original.runId, rows: original.rows.length,
    additionalStarts: starts, sourceIo: provider.sourceIo}));
} finally {
  physical.restore();
}
`;

export async function checkAdoptedDuckDbQueryRowBound({root, consumer, cli}: {
  root: string; consumer: string; cli: string;
}) {
  await mkdir(root, {mode: 0o700});
  const requireInstalled = createRequire(join(consumer, 'package.json'));
  const duckdb: typeof import('@duckdb/node-api') = requireInstalled('@duckdb/node-api');
  const packageDirectory = join(consumer, 'node_modules/@actql/local-node');
  const {connect}: typeof import('@actql/node') = await import(
    pathToFileURL(requireInstalled.resolve('@actql/node')).href);
  const fixture = await inspectNativeLocalSourceFixture();
  const definition = fixture.sourceOriginal.native.source;
  // Select one numeric column. The authored output fits the original Host artifact
  // byte limit, while the Source still has to deliver more than 1,000 cells.
  const expected = Array.from({length: rowCount}, (_, index) => ({id: index % 9 + 1}))
    .sort((left, right) => left.id - right.id);
  type Capacity = NonNullable<Parameters<typeof writeNativeDuckDbSources>[0]['capacity']>;
  const {capacity} = fixture.environment.host_policy_profile as {
    capacity: Capacity & {max_artifact_bytes: number; max_artifact_rows: number};
  };
  assert(rowCount <= capacity.max_artifact_rows);
  assert(Buffer.byteLength(JSON.stringify(expected)) <= capacity.max_artifact_bytes);
  const database = join(root, 'records.duckdb');
  const instance = await duckdb.DuckDBInstance.create(database);
  try {
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
      await connection.run(
        `INSERT INTO records SELECT CAST(i % 9 + 1 AS DOUBLE), NULL FROM range(${rowCount}) t(i)`);
      await connection.run('INSERT INTO records VALUES (0, NULL)');
    } finally {
      connection.closeSync();
    }
  } finally {
    instance.closeSync();
  }

  const directory = join(root, 'installed');
  const {runtime, configurationDirectory} = await writeNativeDuckDbSources({directory,
    checkedEnvironment: fixture.environment, capacity, resultNames: ['answer'],
    sources: [{database, schema: 'main', table: 'records',
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
  }, packageDirectory);
  const installedEnvironment = JSON.parse(await readFile(join(configurationDirectory, 'environment.json'), 'utf8'));
  assert.deepEqual(installedEnvironment.host_policy_profile.capacity, capacity);
  const settings = join(configurationDirectory, 'source-installation.json');
  const installation = JSON.parse(await readFile(settings, 'utf8'));
  const source: {ledger: unknown; dispatch: {
    capacity: {max_rows: number};
    native: {physical: {max_rows: number; max_cells: number; max_nodes: number}};
    transport: {max_rows: number; max_bytes: number};
    local_execution: unknown;
  }} = installation.native.source;
  source.dispatch = {
    ...source.dispatch,
    capacity: {...source.dispatch.capacity, max_rows: sourceRows},
    native: {...source.dispatch.native, physical: {...source.dispatch.native.physical,
      max_rows: sourceRows, max_cells: sourceCells, max_nodes: sourceNodes}},
    transport: {...source.dispatch.transport, max_rows: sourceRows},
  };
  assert(source.dispatch.transport.max_bytes >= rowCount * 21,
    'The existing Source wire limit covers the returned numeric cells and framing');
  assert.deepEqual(source.dispatch.local_execution, definition.dispatch.local_execution);
  assert.deepEqual(source.ledger, definition.ledger);
  const runInstallation = JSON.parse(await readFile(join(configurationDirectory, 'run-installation.json'), 'utf8'));
  const originalRun: Readonly<Record<string, unknown>> = fixture.runOriginal.native.run;
  for (const key of ['store_capacity_bytes', 'store_objects', 'store_record_bytes', 'result_payload_bytes'] as const) {
    assert.deepEqual(runInstallation.native.run[key], originalRun[key]);
  }
  assert.equal(Object.hasOwn(runInstallation.native.run, 'compute_engine'), false);
  await writeFile(settings, JSON.stringify(installation));
  await adoptNativeLocalForTest({directory, runtime, configurationDirectory,
    environment: {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: cli}});

  const originalProgram = JSON.parse(await readFile(
    new URL('../../../../scripts/fixtures/native-local-cli/source-program.json', import.meta.url), 'utf8'));
  const [acquire, compute] = originalProgram.stages;
  const program = {...originalProgram, stages: [acquire, {...compute,
    steps: [{from: 'rows', as: 'selected', sort: [{field: 'id', dir: 'asc', nulls: 'last'}]}]}]};
  const adoptedDatabase = join(directory, 'records.duckdb');
  const physical = observeTwoSourceProvider(duckdb, {source: adoptedDatabase});
  const handoff = join(directory, 'query-row-bound-original.json');
  let runId: string;
  try {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    try {
      const submissionRef = client.newSubmission({nonce: 'duckdb-query-source-row-bound'});
      const run = await client.startSource(JSON.stringify(program), {format: 'json', submissionRef});
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      const {sourceReads, sourceReadSessions} = physical.snapshot();
      assert.equal(state.status, 'succeeded', JSON.stringify({state, sourceReads, sourceReadSessions}));
      assert.equal(state.control?.physical_stop, 'confirmed');
      const result = run.result('answer');
      const rows = await result.all({maxRows: rowCount});
      assert.deepEqual(rows, expected);
      assert.deepEqual((await result.describe()).columns, [{name: 'id', contract: {nullable: false, type: 'number'}}]);
      runId = state.run_id;
      await writeFile(handoff, JSON.stringify({submissionRef, ref: run.ref, runId, rows}), {flag: 'wx'});
    } finally {
      await client.close();
    }
    const observed = physical.snapshot();
    assert.equal(observed.sourceReadSessions, 1);
    assert.deepEqual(observed.sourceProviderOpens, [adoptedDatabase]);
    assert.equal(observed.sourceReadCommands.length, 1);
    const [{sql}] = observed.sourceReadCommands;
    assert.ok(typeof sql === 'string');
    assert.match(sql, /\bWHERE\b/iu, 'The checked source predicate reaches DuckDB Query');
  } finally {
    physical.restore();
  }

  const withheld = adoptedDatabase + '.withheld';
  await rename(adoptedDatabase, withheld);
  try {
    const observerUrl = new URL('../../../../scripts/fixtures/public-query-input.mjs', import.meta.url).href;
    const cold = JSON.parse(execFileSync(process.execPath,
      ['--input-type=module', '-e', readColdQuery, directory, handoff, observerUrl],
      {cwd: consumer, encoding: 'utf8', timeout: 30_000}));
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, runId);
    assert.equal(cold.rows, rowCount);
    return {duckdbAdoptedQueryRowBound: {rows: rowCount, queryReads: 1, cold}};
  } finally {
    await rename(withheld, adoptedDatabase);
  }
}
