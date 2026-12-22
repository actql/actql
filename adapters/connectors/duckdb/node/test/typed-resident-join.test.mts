import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, readFile, realpath, rm } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join } from 'node:path';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { bindCooperativeDuckDBCompute } from '../cooperative-compute.mjs';
import { runNativeHostQuery } from '../host.mjs';
import { loadDuckDBCooperativeRuntime } from '../native-runtime.mjs';
import { runCapturedStrategy } from '../../../../host-node/entry.mjs';
import { prepareDuckDBStrategyConfiguration } from '../configuration.mjs';
import { canonical, hash, typedCatalog } from './typed-catalog.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';
import type {CapturedUsage, ContractWires, JoinFixtureRuntime} from './captured-join-fixture.mjs';

type ScalarCase = readonly [name: string, sqlType: string, field: Parameters<typeof typedCatalog>[1],
  highSql: string, lowSql: string, high: string | number | boolean, low: string | number | boolean];

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };
// Authored values/order, not expectations obtained from either execution engine.
const cases: readonly ScalarCase[] = [
  ['text', 'VARCHAR', { type: 'string' }, "chr(57344)", "chr(65536)", '\ue000', '\u{10000}'],
  ['boolean', 'BOOLEAN', { type: 'boolean' }, 'TRUE', 'FALSE', true, false],
  ['integer', 'BIGINT', { type: 'number' }, '9007199254740992', '-2', 9007199254740992, -2],
  ['number', 'DOUBLE', { type: 'number' }, '1.5', '-1.5', 1.5, -1.5],
  ['decimal', 'DECIMAL(38,2)', { type: 'decimal', precision: 38, scale: 2 },
    "'999999999999999999999999999999999999.99'", "'-1.00'",
    '999999999999999999999999999999999999.99', '-1.00'],
  ['date', 'DATE', { type: 'date' }, "DATE '9999-12-31'", "DATE '0001-01-01 (BC)'", '9999-12-31', '0000-01-01'],
  ['timestamp', 'TIMESTAMPTZ', { type: 'timestamp' },
    "TIMESTAMPTZ '9999-12-31 23:59:59.999+00'", "TIMESTAMPTZ '1969-12-31 23:59:59.999+00'",
    '9999-12-31T23:59:59.999Z', '1969-12-31T23:59:59.999Z'],
];

test('typed composite join and count preserve fixed capture across Local fresh and resident DAGs', async () => {
  const exec = promisify(execFile);
  for (const name of ['connectors/duckdb/host_node', 'connectors_builtin_node',
    'connectors/duckdb/conformance']) {
    await exec('moon', ['build', '--target', 'js', '--release', `src/${name}`], { cwd: root });
  }
  const moon: JoinFixtureRuntime = await import(pathToFileURL(join(root,
    '_build/js/release/build/connectors/duckdb/conformance/conformance.js')) as unknown as string);
  const source = await readFile(join(root, 'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
  const match = source.split('fn query_amount_nullable_catalog')[1].match(/query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")/);
  const seed = JSON.parse(JSON.parse(match![1])) as Parameters<typeof typedCatalog>[0];
  const contracts = await pinnedEngineContracts(root);
  const shared = await Promise.all(['actql-query-acquisition.json', 'actql-query-process-evidence.json']
    .map(name => readFile(join(root, 'spec/contracts', name), 'utf8')));
  const output = (fields: readonly string[]) => ({ r: { from: 'out', fields } });
  const branch = (id: string) => ({ id, inputs: { x: { result: { stage: 'acquire', result: 'r' } } },
    steps: [{ filter: 'id > 0' }, { select: ['id', 'amount'], as: 'out' }], results: output(['id', 'amount']) });
  const program = JSON.stringify({ version: 'actql/0.1', id: 'typed-resident',
    params: { minimum: { type: 'number', nullable: false } }, stages: [
      { id: 'acquire', inputs: { remote: { connector: 'crm/main', resource: 'r' } },
        steps: [{ filter: 'id > $minimum' }, { select: ['id', 'amount'], as: 'out' }], results: output(['id', 'amount']) },
      branch('a'), branch('b'),
      { id: 'joined', inputs: { l: { result: { stage: 'a', result: 'r' } }, r: { result: { stage: 'b', result: 'r' } } },
        steps: [{ from: 'l', join: { with: 'r', kind: 'inner',
          on: [{ left: 'amount', right: 'amount' }, { left: 'id', right: 'id' }],
          select: { amount: 'left.amount' } }, as: 'out' }], results: output(['amount']) },
      { id: 'counted', inputs: { x: { result: { stage: 'joined', result: 'r' } } },
        steps: [{ group: { by: ['amount'], aggregates: { n: { fn: 'count' }, p: { fn: 'count', field: 'amount' } } }, as: 'out' }],
        results: output(['amount', 'n', 'p']) },
    ], results: { out: { from: { stage: 'counted', result: 'r' } } } });
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'typed-resident-join-'));
  try {
    for (const [name, sqlType, type, highSql, lowSql, high, low] of cases) {
      const environment = typedCatalog(seed, { ...type, nullable: true });
      const path = join(directory, `${name}.duckdb`);
      const write = async (reset: boolean | 'empty') => {
        const db = await DuckDBInstance.create(path);
        const connection = await db.connect();
        try {
          if (!reset) await connection.run(`CREATE TABLE records(id DOUBLE, amount ${sqlType})`);
          await connection.run('DELETE FROM records');
          if (reset !== 'empty') await connection.run(`INSERT INTO records VALUES (3,${highSql}),(3,NULL),(3,${lowSql}),(3,${highSql})`);
        } finally { connection.closeSync(); db.closeSync(); }
      };
      await write(false);
      const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
      let freshBytes!: bigint;
      for (const placement of ['local', 'duckdb', 'resident']) {
        await write(true);
        const f = moon.strategyFixtureJoinCreate(canonical(environment), environment.evidence_bundle_cid, ...(contracts as unknown as ContractWires), ...(shared as [string, string]), program);
        const capture = await runNativeHostQuery(grant, moon.strategyFixtureAcquisition(f), limits);
        let execution;
        try {
          assert.equal(moon.strategyFixtureOpen(f, capture.source()), true);
          await write('empty'); // Neither branch may reread the source.
          const dispatch = placement === 'resident' ? moon.strategyFixtureResidentDispatch(f) : moon.strategyFixtureDispatch(f);
          if (placement !== 'resident') assert.equal(moon.strategyFixtureReplan(f, placement === 'local' ? 20n : 1n), true);
          execution = await runCapturedStrategy(dispatch as Parameters<typeof runCapturedStrategy>[0], {duckdb: prepareDuckDBStrategyConfiguration({transportLimits: limits, importLimits: { maxRows: 100, maxCells: 1000 }})});
          assert.equal(execution.status, 'host-tasks-completed', `${name}/${placement}: ${execution.failure}`);
          assert.deepEqual(execution.completed.map(item => item.realization), Array(4).fill(placement === 'resident' ? 'duckdb-resident' : placement));
          assert.equal(moon.strategyFixtureCid(f, 3), hash([high, high, low, high, high].map(amount => ({ amount }))), `${name} join order`);
          const expected = hash([{ amount: low, n: 1, p: 1 }, { amount: high, n: 4, p: 4 }]);
          assert.equal(moon.strategyFixtureCid(f, 4), expected, `${name} group order and counts`);
          if (placement === 'duckdb') freshBytes = (execution.usage() as CapturedUsage).transferredBytes;
          if (placement === 'resident') assert((execution.usage() as CapturedUsage).transferredBytes < freshBytes);
          capture.close();
          for (const task of [1, 2, 3]) moon.strategyFixtureCloseOutput(f, task);
          assert.equal(moon.strategyFixtureCid(f, 4), expected, `${name} independent completion`);
        } finally {
          try { await execution?.close(); }
          finally { capture.close(); }
        }
        assert.equal((execution.usage() as CapturedUsage).heldBytes, 0n);
        assert.equal((execution.usage() as CapturedUsage).reservedExecutionBytes, 0n);
        assert.equal(execution.cleanupPending(), false);
      }
      if (name === 'number') {
        await write(true);
        const f = moon.strategyFixtureJoinCreate(canonical(environment), environment.evidence_bundle_cid,
          ...(contracts as unknown as ContractWires), ...(shared as [string, string]), program);
        const capture = await runNativeHostQuery(grant, moon.strategyFixtureAcquisition(f), limits);
        try {
          assert.equal(moon.strategyFixtureOpen(f, capture.source()), true);
          await write('empty');
          let physicalCalls = 0;
          const physical = bindCooperativeDuckDBCompute(limits);
          const observed = await moon.strategyFixtureCooperativeJoin(f, (...args) => {
            physicalCalls += 1;
            return physical(...args);
          });
          assert(physicalCalls > 0);
          assert.deepEqual(JSON.parse(observed), {
            completed: 4, closed: true,
            joined: hash([high, high, low, high, high].map(amount => ({amount}))),
            counted: hash([{amount: low, n: 1, p: 1}, {amount: high, n: 4, p: 4}]),
          });
        } finally { capture.close(); }
      }
    }
  } finally { await rm(directory, { recursive: true, force: true }); }
});

test('Local and DuckDB select the same Named Results from two DuckDB files', async t => {
  await promisify(execFile)('moon', ['build', '--target', 'js', '--release',
    'src/connectors/duckdb/host_node',
    'src/connectors/duckdb/conformance'], {cwd: root});
  const moon: JoinFixtureRuntime = await import(pathToFileURL(join(root,
    '_build/js/release/build/connectors/duckdb/conformance/conformance.js')).href);
  const sharedSource = await readFile(join(root,
    'src/platform_native/remote_resident_source_compute_tests/distinct_sources_wbtest.mbt'), 'utf8');
  const [environment, program] = [...sharedSource.matchAll(/^  #\|(\{.*\})$/gm)].map(match => match[1]);
  assert(environment && program);
  const environmentCid = JSON.parse(environment).evidence_bundle_cid;
  const contracts = await pinnedEngineContracts(root);
  const [query, evidence] = await Promise.all(['actql-query-acquisition.json', 'actql-query-process-evidence.json']
    .map(name => readFile(join(root, 'spec/contracts', name), 'utf8')));
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, {recursive: true});
  const directory = await mkdtemp(join(base, 'cooperative-two-source-'));
  const left = join(directory, 'left.duckdb'), right = join(directory, 'right.duckdb');
  try {
    for (const [file, rows] of [[left, '(1, 11), (2, 22)'], [right, '(1, 111), (2, 222), (3, 333)']]) {
      const database = await DuckDBInstance.create(file);
      const connection = await database.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
        await connection.run(`INSERT INTO records VALUES ${rows}`);
      } finally { connection.closeSync(); database.closeSync(); }
    }
    const readPaths: string[] = [];
    const statements = new Map<string, string[]>();
    const ports = await loadDuckDBCooperativeRuntime();
    const physicalRead = ports.bindCooperativeDuckDBRead(limits);
    const readSource = (expected: string, beforeRead?: () => Promise<void>): typeof physicalRead =>
      async (path, memory, maxRows, maxBytes, read, current) => {
        assert.equal(path, expected);
        readPaths.push(path);
        const issued: string[] = [];
        statements.set(path, issued);
        if (beforeRead) await beforeRead();
        return physicalRead(path, memory, maxRows, maxBytes, command => read((statement, fields, chunk) => {
          issued.push(statement.sql);
          return command(statement, fields, chunk);
        }), current);
      };
    const physicalCompute = ports.bindCooperativeDuckDBCompute(limits);
    const run = (allowRight: boolean, nativeMilliseconds: bigint, current: () => boolean,
      compute: typeof physicalCompute, document = program, leftPlanning = '', observeRelease?: () => Promise<boolean>,
      sourceCurrent?: () => boolean, beforeRightRead?: () => Promise<void>) => moon.cooperativeJoinSourcesFixture(
      environment, environmentCid, document, ...(contracts as unknown as ContractWires), query, evidence, left, right,
      allowRight, nativeMilliseconds, current, readSource(left), readSource(right, beforeRightRead),
      compute, leftPlanning, observeRelease, sourceCurrent);
    const noDuckDB = () => { throw new Error('Unexpected DuckDB compute'); };
    const denied = await run(false, 1n, () => true, noDuckDB);
    assert.equal(JSON.parse(denied), null);
    assert.deepEqual(readPaths.splice(0), [left]);
    await t.test('authorization loss while awaiting a Source leaves its attempt unused', async () => {
      let allowed = true;
      const opened: unknown[] = [];
      const create = DuckDBInstance.create;
      const observer = t.mock.method(DuckDBInstance, 'create', function (...args: Parameters<typeof create>) {
        opened.push(args[0]);
        return create.call(DuckDBInstance, ...args);
      });
      try {
        const refused = await run(true, 1n, () => true, noDuckDB, program, '', undefined, () => allowed, async () => {
          await Promise.resolve();
          allowed = false;
        });
        assert.deepEqual(JSON.parse(refused), {closed: true, attempts: 1, settled: true});
        assert.deepEqual(opened, [await realpath(left)]);
        assert.deepEqual(readPaths.splice(0), [left, right]);
      } finally { observer.mock.restore(); }
    });
    const duckdbResultQueries: string[] = [];
    let physicalCalls = 0;
    const result = await run(true, 1n, () => true, (memory, rows, bytes, charge, execute, current) => {
      physicalCalls += 1;
      return physicalCompute(memory, rows, bytes, charge, (begin, command, commit) => execute(begin,
        (...args) => {
          if (/^\s*SELECT\b/iu.test(args[0].sql)) duckdbResultQueries.push(args[0].sql);
          return command(...args);
        }, commit), current);
    });
    // Only the filtered left branch can run in DuckDB. The JOIN followed by ORDER BY runs locally.
    assert.equal(physicalCalls, 1);
    assert.deepEqual(duckdbResultQueries, [
      'SELECT "id" AS "id", "amount" AS "amount" FROM "main"."owned_input" WHERE CAST("id" AS DOUBLE) >= ?',
    ]);
    assert.deepEqual(JSON.parse(result), [
      {name: 'left', rows: [{id: 1, amount: 11}, {id: 2, amount: 22}],
        logical_cid: 'sha256:e9144ba1f954a0fdd13cea638c1ee1de194a7676ea77e2352cda65710e6ab15a',
        schema_cid: 'sha256:bfa97ad45a64359561649b04e9e23326736ce2c4eefa22d6ac95dc112984093c'},
      {name: 'joined', rows: [{id: 2, left_amount: 22, right_amount: 222}, {id: 1, left_amount: 11, right_amount: 111}],
        logical_cid: 'sha256:1f3d4880bad407b9d2a11bb0308b6a2be4a72b4ad3336aff141e0d586007d994',
        schema_cid: 'sha256:4623c0ceeee80fad272af37f10064cd4d8203a7961c42ab357ee2d547574bf3c'},
    ]);
    assert.deepEqual(readPaths.splice(0), [left, right]);
    const local = await run(true, 100n, () => true, noDuckDB);
    assert.deepEqual(JSON.parse(local), JSON.parse(result));
    assert.deepEqual(readPaths.splice(0), [left, right]);
    assert.equal(statements.get(left)?.length, 2);
    assert.equal(statements.get(right)?.length, 2);
    assert.match(statements.get(left)![1], /\bwhere\b/iu);
    assert.match(statements.get(right)![1], /\bwhere\b/iu);
    const leftPriority = JSON.stringify({policy: 'priority', priority: ['broadQuery', 'nativeQuery']});
    const priorityResult = await run(true, 100n, () => true, noDuckDB, program, leftPriority);
    assert.deepEqual(JSON.parse(priorityResult), JSON.parse(local));
    assert.deepEqual(readPaths.splice(0), [left, right]);
    assert.equal(statements.get(left)?.length, 2);
    assert.equal(statements.get(right)?.length, 2);
    assert.doesNotMatch(statements.get(left)![1], /\bwhere\b/iu);
    assert.match(statements.get(right)![1], /\bwhere\b/iu);
    const mixed = program.replace('"filter":"id >= 0"', '"filter":"id + 1 >= 1"');
    assert.notEqual(mixed, program);
    const broadAndExact = await run(true, 100n, () => true, noDuckDB, mixed);
    assert.deepEqual(JSON.parse(broadAndExact), JSON.parse(result));
    assert.deepEqual(readPaths.splice(0), [left, right]);
    assert.equal(statements.get(left)?.length, 2);
    assert.equal(statements.get(right)?.length, 2);
    assert.doesNotMatch(statements.get(left)![1], /\bwhere\b/iu);
    assert.match(statements.get(right)![1], /\bwhere\b/iu);
    const staleDuckDB = await run(true, 1n, () => false, noDuckDB);
    assert.equal(JSON.parse(staleDuckDB), null);
    assert.deepEqual(readPaths.splice(0), [left, right]);
    const deniedLocal = await run(false, 100n, () => true, noDuckDB);
    assert.equal(JSON.parse(deniedLocal), null);
    assert.deepEqual(readPaths.splice(0), [left]);
    await t.test('a failed DuckDB close releases the same work without executing it again', async () => {
      const observe = Promise.withResolvers<boolean>();
      const close = DuckDBInstance.prototype.closeSync;
      let first: DuckDBInstance | undefined, failures = 0, closes = 0, queries = 0, physicalCalls = 0;
      let intercept = false;
      const closeFault = t.mock.method(DuckDBInstance.prototype, 'closeSync', function (this: DuckDBInstance) {
        if (intercept && first === undefined) {
          first = this;
          failures += 1;
          throw new Error('Injected DuckDB close failure');
        }
        close.call(this);
        if (first === this) {
          closes += 1;
          observe.resolve(true);
        }
      });
      try {
        const result = await run(true, 1n, () => true, async (memory, rows, bytes, charge, execute, current) => {
          intercept = true;
          physicalCalls += 1;
          return physicalCompute(memory, rows, bytes, charge, (begin, command, commit) => execute(begin,
            (...args) => {
              if (/^\s*SELECT\b/iu.test(args[0].sql)) queries += 1;
              return command(...args);
            }, commit), current);
        }, program, '', () => observe.promise);
        assert.deepEqual(JSON.parse(result), {pending: true, closed: true, settled: true});
        assert.deepEqual({physicalCalls, queries, failures, closes}, {physicalCalls: 1, queries: 1, failures: 1, closes: 1});
      } finally { closeFault.mock.restore(); }
    });
    await t.test('a completed DuckDB task keeps its holding until the original release succeeds', async () => {
      let physicalCalls = 0, releaseCalls = 0;
      const observed = await run(true, 1n, () => true, async (...args) => {
        const first = physicalCalls++ === 0;
        const result = await physicalCompute(...args);
        if (!first) return result;
        assert.equal(result.completed, true);
        return {...result, release() {
          releaseCalls += 1;
          return releaseCalls > 1 && result.release();
        }};
      }, program, '', async () => releaseCalls === 1);
      assert.deepEqual(JSON.parse(observed), {outputs: JSON.parse(result), pending: true, closed: true, settled: true});
      assert.deepEqual({physicalCalls, releaseCalls}, {physicalCalls: 1, releaseCalls: 2});
    });
  } finally { await rm(directory, {recursive: true, force: true}); }
});
