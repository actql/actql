import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, readFile, rename, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest}
  from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {typedCatalog} from '../node/test/typed-catalog.mjs';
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


export async function checkAdoptedDuckDbOrder({root, consumer, cli}: {
  root: string; consumer: string; cli: string;
}) {
  await mkdir(root, {mode: 0o700});
  const requireInstalled = createRequire(join(consumer, 'package.json'));
  const duckdb: typeof import('@duckdb/node-api') = requireInstalled('@duckdb/node-api');
  const {connect}: typeof import('@actql/node') = await import(
    pathToFileURL(requireInstalled.resolve('@actql/node')).href);
  const packageDirectory = join(consumer, 'node_modules/@actql/local-node');
  const fixture = await inspectNativeLocalSourceFixture();
  const database = join(root, 'records.duckdb');
  // The ordered companion has 10 rows of 15 cells. Retiring its original
  // backing takes more than one cleanup slice before either client can return.
  const extraFields = Array.from({length: 13}, (_, index) => 'v' + String(index).padStart(2, '0'));
  const fields = Object.fromEntries(extraFields.map(name => [name, {type: 'number', nullable: false}]));
  const extraColumns = extraFields.map(name => name + ' DOUBLE NOT NULL').join(', ');
  const extraLiterals = extraFields.map((_, index) => index).join(', ');

  const memory = await duckdb.DuckDBInstance.create(database);
  try {
    const connection = await memory.connect();
    try {
      await connection.run(`CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE, ${extraColumns})`);
      await connection.run(`INSERT INTO records SELECT id, amount, ${extraLiterals}
        FROM (VALUES (7, 9), (5, 8), (4, NULL), (2, 9)) t(id, amount)`);
      await connection.run(`INSERT INTO records SELECT i + 100, -i - 1, ${extraLiterals} FROM range(26) t(i)`);
    } finally { connection.closeSync(); }
  } finally { memory.closeSync(); }

  const base = fixture.environment;
  type OrderCatalog = Parameters<typeof typedCatalog>[0];
  const environment = typedCatalog(base as unknown as OrderCatalog,
    {type: 'number', nullable: true}, {key: true, limit: true, fields}) as unknown as typeof base;
  const directory = join(root, 'installed');
  const {runtime, configurationDirectory} = await writeNativeDuckDbSources({
    directory, checkedEnvironment: environment, resultNames: ['answer'], standardResultStore: true,
    sources: [{database, schema: 'main', table: 'records', alias: 'ordered_records'}],
  }, packageDirectory);
  // Adopt the exact fixture extent. Only the final mutation exceeds it.
  const settings = join(configurationDirectory, 'source-installation.json');
  const installation = JSON.parse(await readFile(settings, 'utf8'));
  const dispatch = installation.native.source.dispatch;
  dispatch.capacity.max_rows = 30;
  dispatch.native.physical.max_rows = 30;
  dispatch.transport.max_rows = 30;
  await writeFile(settings, JSON.stringify(installation));
  await adoptNativeLocalForTest({directory, runtime, configurationDirectory,
    environment: {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: cli}});

  const program = (residual: boolean, offset = 1, count = 10) => ({
    version: 'actql/0.1', id: 'adopted_order',
    stages: [{id: 'scan', inputs: {remote: {connector: 'crm/main', resource: 'r', view: 'v'}},
      steps: [
        ...(residual ? [{filter: 'id > 0', as: 'filtered'}] : []),
        {sort: [{field: 'amount', dir: 'desc', nulls: 'first'},
          {field: 'id', dir: 'asc', nulls: 'last'}], as: 'ordered'},
        {take: {count, offset}, as: 'picked'},
      ],
      results: {rows: {from: 'picked', fields: ['id', 'amount']}}}],
    results: {answer: {from: {stage: 'scan', result: 'rows'}}},
  });
  const expected = [{id: 2, amount: 9}, {id: 7, amount: 9}, {id: 5, amount: 8},
    ...Array.from({length: 7}, (_, index) => ({id: index + 100, amount: -index - 1}))];
  const adoptedDatabase = join(directory, 'records.duckdb');
  const full = [{id: 4, amount: null}, ...expected,
    ...Array.from({length: 19}, (_, index) => ({id: index + 107, amount: -index - 8}))];
  assert.equal(full.length, dispatch.transport.max_rows);
  // Count actual fetched rows, including the validation witness separately.
  const stream = duckdb.DuckDBPreparedStatement.prototype.stream;
  let transferred = 0, witnesses = 0;
  duckdb.DuckDBPreparedStatement.prototype.stream = async function(...args: Parameters<typeof stream>) {
    const result = await stream.apply(this, args);
    const count = result.columnCount;
    const witness = count === 3 && ['n', 'k', 'invalid'].every((name, i) => result.columnName(i) === name);
    const fetch = result.fetchChunk.bind(result);
    result.fetchChunk = async () => {
      const chunk = await fetch();
      if (count === 2 + extraFields.length) transferred += chunk?.rowCount ?? 0;
      if (witness) witnesses += chunk?.rowCount ?? 0;
      return chunk;
    };
    return result;
  };
  const physical = observeTwoSourceProvider(duckdb, {source: adoptedDatabase});
  try {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    async function checkExactOrder(run: Awaited<ReturnType<typeof client.startSource>>, signal: AbortSignal) {
      const explain = await run.explain({signal});
      assert.deepEqual(explain.run_ref, run.ref);
      const decisions = explain.execution_attempts?.flatMap(attempt => attempt.source_pushdown ?? []) ?? [];
      assert.deepEqual(decisions.map(step => [step.operation, step.decision]),
        [['order_by', 'exact'], ['limit', 'exact']]);
    }
    try {
      for (const [residual, offset, count, nonce, wanted, validated] of [
        [false, 1, 10, 'exact-take', expected, true],
        [true, 1, 10, 'residual-take', expected, false],
        [false, 30, 10, 'empty-take', [], true],
        [false, 0, full.length, 'full-take', full, false],
      ] as const) {
        transferred = witnesses = 0;
        const before = physical.snapshot().sourceReadCommands.length;
        const submissionRef = client.newSubmission({nonce});
        const run = await client.startSource(JSON.stringify(program(residual, offset, count)), {format: 'json', submissionRef});
        const signal = AbortSignal.timeout(30_000);
        const state = await run.wait({until: 'terminal', signal});
        assert.equal(state.status, 'succeeded', JSON.stringify({state, physical: physical.snapshot()}));
        assert.equal(state.control?.physical_stop, 'confirmed');
        const rows = await run.result('answer').all({maxRows: Math.max(expected.length, wanted.length)});
        assert.deepEqual(rows, wanted);
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, run.ref);
        assert.equal((await (await client.attach(run.ref)).status()).run_id, state.run_id);
        if (validated) await checkExactOrder(run, signal);
        assert.equal(transferred, validated ? rows.length : full.length);
        assert.equal(witnesses, validated ? 1 : 0);
        const commands = physical.snapshot().sourceReadCommands.slice(before);
        assert.equal(commands.length, validated ? 3 : 1);
        const validation = commands[0].sql;
        assert.ok(typeof validation === 'string');
        assert.doesNotMatch(validation, /\bLIMIT\b/iu);
        if (validated) {
          assert.equal(commands[1].session, commands[0].session);
          assert.match(validation, / WHERE FALSE$/u);
          assert.match(commands[1].sql!, / LIMIT 31\) AS checked_input/u);
          assert.match(commands[1].sql!, /count\(DISTINCT "id"\)/iu);
          assert.match(commands[1].sql!, /isfinite\("amount"\)/iu);
          assert.equal(commands[2].session, commands[0].session);
          const ordered = commands[2].sql;
          assert.ok(typeof ordered === 'string');
          assert.match(ordered, /ORDER BY .+ LIMIT 10 OFFSET /u);
          assert.ok(ordered.endsWith('OFFSET ' + offset));
        }
      }
      transferred = witnesses = 0;
      const before = physical.snapshot().sourceReadCommands.length;
      const sql = 'SELECT id, amount FROM ordered_records ORDER BY amount DESC NULLS FIRST, id ASC LIMIT 10 OFFSET 1 |> RESULT answer';
      const signal = AbortSignal.timeout(30_000);
      const checked = await client.check(sql, {kind: 'text', scope: 'bound_input', format: 'sql', signal});
      assert('report' in checked && checked.report.verdict === 'verified', JSON.stringify(checked));
      assert.equal(physical.snapshot().sourceReadCommands.length, before);
      const run = await client.startSource(sql, {format: 'sql', signal});
      const state = await run.wait({until: 'terminal', signal});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.deepEqual(await run.result('answer').all({signal}), expected);
      assert.equal(transferred, expected.length);
      assert.equal(witnesses, 1);
      const commands = physical.snapshot().sourceReadCommands.slice(before);
      assert.equal(commands.length, 3);
      assert(commands.every(command => command.session === commands[0].session));
      assert.match(commands[0].sql!, / WHERE FALSE$/u);
      assert.match(commands[1].sql!, /count\(DISTINCT "id"\)/iu);
      assert.match(commands[1].sql!, /isfinite\("amount"\)/iu);
      assert.match(commands[2].sql!, /ORDER BY .+ LIMIT 10 OFFSET 1$/u);
      await checkExactOrder(run, signal);
      assert.equal(physical.snapshot().sourceReadCommands.length, before + 3);
    } finally { await client.close(); }
  } finally {
    physical.restore();
    duckdb.DuckDBPreparedStatement.prototype.stream = stream;
  }

  const runtimeEnvironment = await nativeLocalAdoptionRuntimeForTest(runtime);
  const native = (args: string[]) => execFileSync(cli, ['--mode', 'local',
    '--config-root', configurationDirectory, '--config-file', 'config.json', ...args], {
    cwd: directory, encoding: 'utf8', timeout: 30_000,
    env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtimeEnvironment},
  });
  const withheld = adoptedDatabase + '.withheld';
  async function readNativeOrder(request: string, offset: number, rows: typeof full) {
    const handoff = join(directory, request + '.json');
    await writeFile(join(configurationDirectory, 'order.json'), JSON.stringify(program(false, offset, rows.length)));
    const nativeSubmission = native(['new-submission', '--request-id', request]);
    await writeFile(join(configurationDirectory, 'ordered-submission.json'), nativeSubmission);
    const state = JSON.parse(native(['run', '--program-file', 'order.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', 'ordered-submission.json', '--operation-attempt-id', request]));
    assert.equal(state.status, 'succeeded');
    const observed = JSON.parse(native(['lookup-submission', '--submission-ref-file', 'ordered-submission.json']));
    await writeFile(handoff, JSON.stringify({submissionRef: JSON.parse(nativeSubmission),
      ref: observed.ref, runId: state.run_id, rows}), {flag: 'wx'});
    await rename(adoptedDatabase, withheld);
    try {
      const observerUrl = new URL('../../../../scripts/fixtures/public-query-input.mjs', import.meta.url).href;
      const cold = JSON.parse(execFileSync(process.execPath,
        ['--input-type=module', '-e', readColdQuery, directory, handoff, observerUrl],
        {cwd: consumer, encoding: 'utf8', timeout: 30_000}));
      assert.equal(cold.runId, state.run_id);
      assert.equal(cold.rows, rows.length);
      return cold;
    } finally { await rename(withheld, adoptedDatabase); }
  }
  const cold = await readNativeOrder('ordered-source-cli', 1, expected);
  await readNativeOrder('ordered-full-cli', 0, full);
  const failures: Error[] = [];
  for (const [nonce, mutation] of [
    ['off-slice-infinity', "UPDATE records SET amount = '-Infinity'::DOUBLE WHERE id = 125"],
    ['off-slice-duplicate', 'UPDATE records SET amount = -26, id = 124 WHERE id = 125'],
    ['over-limit', 'INSERT INTO records SELECT i + 500, -i, ' + extraLiterals + ' FROM range(1000) t(i)'],
  ] as const) {
    try {
      const instance = await duckdb.DuckDBInstance.create(adoptedDatabase);
      try {
        const connection = await instance.connect();
        try {
          // Restore the one fixture row independently of the previous check's result.
          await connection.run('UPDATE records SET id = 125, amount = -26 WHERE id = 125 OR (id = 124 AND amount = -26)');
          await connection.run(mutation);
        } finally { connection.closeSync(); }
      } finally { instance.closeSync(); }
      const probe = observeTwoSourceProvider(duckdb, {source: adoptedDatabase});
      try {
        const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
        try {
          const submissionRef = client.newSubmission({nonce});
          const run = await client.startSource(JSON.stringify(program(false)), {format: 'json', submissionRef});
          const failed = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
          assert.equal(failed.status, 'failed');
          assert.equal(failed.result_available, false);
          assert.equal(failed.control?.physical_stop, 'confirmed');
          assert.equal(failed.terminal_error?.code,
            nonce === 'over-limit' ? 'ACTQL_E_SOURCE_ROW_LIMIT' : 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
          const commands = probe.snapshot().sourceReadCommands;
          assert.equal(commands.length, 2);
          assert.equal(commands[0].session, commands[1].session);
          assert.match(commands[1].sql!, /count\(DISTINCT "id"\)/iu);
          assert.doesNotMatch(commands[1].sql!, /ORDER BY/iu);
          console.log(JSON.stringify({duckdbOrderedSourceRefusal: nonce, code: failed.terminal_error?.code,
            physicalStop: failed.control?.physical_stop, statements: commands.length}));
        } finally { await client.close(); }
      } finally { probe.restore(); }
    } catch (cause) {
      failures.push(new Error(nonce, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed DuckDB ordered Source refusals failed');
  return {duckdbAdoptedOrder: {rows: expected.length, cold}};
}
