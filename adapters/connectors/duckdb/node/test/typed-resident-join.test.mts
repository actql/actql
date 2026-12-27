import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, readFile, realpath, rm } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { setImmediate as waitForImmediate } from 'node:timers/promises';
import { join } from 'node:path';
import { DuckDBInstance } from '@duckdb/node-api';

import { loadDuckDBCooperativeRuntime } from '../native-runtime.mjs';

import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';

import type {ContractWires, JoinFixtureRuntime} from './captured-join-fixture.mjs';

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };
// Authored values/order, not expectations obtained from either execution engine.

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
    const observeResultQueries = (queries: string[]): typeof physicalCompute =>
      (memory, rows, bytes, charge, execute, current, start) =>
        physicalCompute(memory, rows, bytes, charge, (begin, command, commit) => execute(begin,
          (...args) => {
            if (/^\s*SELECT\b/iu.test(args[0].sql)) queries.push(args[0].sql);
            return command(...args);
          }, commit), current, start);
    const run = (allowRight: boolean, nativeMilliseconds: bigint, current: () => boolean,
      compute: typeof physicalCompute, document = program, leftPlanning = '', observeRelease?: () => Promise<boolean>,
      sourceCurrent?: () => boolean, beforeRightRead?: () => Promise<void>, stopTask = -1) => moon.cooperativeJoinSourcesFixture(
      environment, environmentCid, document, ...(contracts as unknown as ContractWires), query, evidence, left, right,
      allowRight, nativeMilliseconds, current, readSource(left), readSource(right, beforeRightRead),
      compute, leftPlanning, observeRelease, sourceCurrent, stopTask);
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
    await t.test('a later physical Source failure keeps and then returns the earlier capture on the same ledger', async t => {
      const leftPath = await realpath(left);
      const rightPath = await realpath(right);
      const opened: unknown[] = [];
      const create = DuckDBInstance.create;
      const openFailure = t.mock.method(DuckDBInstance, 'create', function (...args: Parameters<typeof create>) {
        opened.push(args[0]);
        if (args[0] === rightPath) return Promise.reject(new Error('Second DuckDB Source open failed'));
        return create.call(DuckDBInstance, ...args);
      });
      try {
        const failed = await run(true, 1n, () => true, noDuckDB);
        assert.deepEqual(JSON.parse(failed), {
          failed_task: 1, earlier_capture_preserved: true, closed: true, attempts: 2, settled: true,
        });
        assert.deepEqual(opened, [leftPath, rightPath]);
        assert.deepEqual(readPaths.splice(0), [left, right]);
      } finally { openFailure.mock.restore(); }
    });
    const duckdbResultQueries: string[] = [];
    const recordDuckDBResults = observeResultQueries(duckdbResultQueries);
    let physicalCalls = 0;
    const result = await run(true, 1n, () => true, (...args) => {
      physicalCalls += 1;
      return recordDuckDBResults(...args);
    });
    // The bounded JOIN with stable ordering is task 2 and the independent FILTER is task 3.
    assert.equal(physicalCalls, 2);
    assert.equal(duckdbResultQueries.length, 2);
    assert.match(duckdbResultQueries[0], /INNER JOIN/u);
    assert.ok(duckdbResultQueries[0].endsWith(
      'ORDER BY "l"."c1" DESC NULLS LAST, "l"."c0" ASC NULLS LAST, "r"."c0" ASC NULLS LAST, ' +
      'l."__ordinal" ASC, r."__ordinal" ASC'));
    assert.equal(duckdbResultQueries[1],
      'SELECT "id" AS "id", "amount" AS "amount" FROM "main"."owned_input" WHERE CAST("id" AS DOUBLE) >= ?');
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
    await t.test('cooperative Compute charges only actual physical start', async t => {
      const cancelled = new AbortController();
      cancelled.abort();
      const cases = [
        {name: 'pre-abort', compute: ports.bindCooperativeDuckDBCompute(limits, cancelled.signal), opens: 0},
        {name: 'invalid physical preparation', compute: ports.bindCooperativeDuckDBCompute({...limits, threads: 0}), opens: 0},
        {name: 'transfer refusal', compute: ports.bindCooperativeDuckDBCompute({...limits, maxTransportBytes: 1}), opens: 1},
      ];
      for (const {name, compute, opens} of cases) {
        await t.test(name, async t => {
          const open = t.mock.method(DuckDBInstance, 'create');
          const readsBefore = readPaths.length;
          let called = 0;
          try {
            const observed = await run(true, 1n, () => true, (...args) => {
              called++;
              return compute(...args);
            });
            const computeOpens = open.mock.calls.filter(call => call.arguments[0] === ':memory:').length;
            assert.deepEqual({called, computeOpens}, {called: 1, computeOpens: opens});
            assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
            assert.deepEqual(JSON.parse(observed), {
              failed_task: 2, compute_attempts: opens, attempts_preserved: true, closed: true, settled: true,
            });
          } finally { open.mock.restore(); }
        });
      }
    });
    await t.test('a failed DuckDB close releases the same work without executing it again', async () => {
      const observe = Promise.withResolvers<boolean>();
      const close = DuckDBInstance.prototype.closeSync;
      let first: DuckDBInstance | undefined, failures = 0, closes = 0, physicalCalls = 0;
      const queries: string[] = [];
      const recordQueries = observeResultQueries(queries);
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
        const result = await run(true, 1n, () => true, (...args) => {
          intercept = true;
          physicalCalls += 1;
          return recordQueries(...args);
        }, program, '', () => observe.promise);
        assert.deepEqual(JSON.parse(result), {pending: true, closed: true, settled: true});
        assert.deepEqual({physicalCalls, failures, closes}, {physicalCalls: 1, failures: 1, closes: 1});
        assert.deepEqual(queries, [duckdbResultQueries[0]]);
      } finally { closeFault.mock.restore(); }
    });
    await t.test('an expired DuckDB cancellation retains both captures until the same Session stops', async () => {
      const readsBefore = readPaths.length;
      const cancellation = new AbortController();
      const cancellableCompute = ports.bindCooperativeDuckDBCompute({...limits, cancelWaitMs: 0}, cancellation.signal);
      let releaseBody!: () => void;
      const heldBody = new Promise<void>(resolve => { releaseBody = resolve; });
      let physicalCalls = 0;
      let readJoin = false;
      let finishPhysical: (() => boolean) | undefined;
      try {
        const stopped = await run(true, 1n, () => true,
          async (memory, rowLimit, byteLimit, charge, execute, current, start) => {
            physicalCalls++;
            const operation = await cancellableCompute(memory, rowLimit, byteLimit, charge,
              (begin, command, commit) => execute(begin, async (...args) => {
                const received = await command(...args);
                if (args[0].sql === duckdbResultQueries[0]) {
                  readJoin = true;
                  cancellation.abort();
                  await heldBody;
                }
                return received;
              }, commit), current, start);
            assert.equal(operation.completed, false);
            assert.equal(operation.stopped, false);
            finishPhysical = operation.release;
            return operation;
          }, program, '', async () => {
            assert.equal(readJoin, true);
            assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
            assert.ok(finishPhysical);
            assert.equal(finishPhysical(), false);
            releaseBody();
            const deadline = AbortSignal.timeout(30_000);
            while (!finishPhysical()) await waitForImmediate(undefined, {signal: deadline});
            return true;
          });
        assert.deepEqual(JSON.parse(stopped), {pending: true, closed: true, settled: true});
        assert.equal(physicalCalls, 1);
        assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
      } finally {
        releaseBody();
      }
    });
    await t.test('a completed DuckDB task keeps its holding until the original release succeeds', async () => {
      const readsBefore = readPaths.length;
      let physicalCalls = 0, releaseCalls = 0;
      const queries: string[] = [];
      const recordQueries = observeResultQueries(queries);
      const observed = await run(true, 1n, () => true, async (...args) => {
        const first = physicalCalls++ === 0;
        const result = await recordQueries(...args);
        if (!first) return result;
        assert.equal(result.completed, true);
        return {...result, release() {
          releaseCalls += 1;
          return releaseCalls > 1 && result.release();
        }};
      }, program, '', async () => releaseCalls === 1);
      assert.deepEqual(JSON.parse(observed), {
        outputs: JSON.parse(result), compute_attempts: 1, attempts_preserved: true,
        pending: true, closed: true, settled: true,
      });
      assert.deepEqual({physicalCalls, releaseCalls}, {physicalCalls: 2, releaseCalls: 2});
      assert.deepEqual(queries, duckdbResultQueries);
      assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
    });
    await t.test('two join inputs from the same Source inspect its DuckDB file once', async t => {
      const document: {stages: {id: string; inputs: {right_rows?: {result: {stage: string}}}}[]} =
        JSON.parse(program);
      document.stages = document.stages.filter(stage => stage.id !== 'acquire_right');
      const joinStage = document.stages.find(stage => stage.id === 'join_sources');
      const rightRows = joinStage?.inputs.right_rows;
      assert.ok(rightRows);
      rightRows.result.stage = 'acquire_left';
      const readsBefore = readPaths.length;
      const physicalSourcePath = await realpath(left);
      const open = t.mock.method(DuckDBInstance, 'create');
      const queries: string[] = [];
      try {
        const observed: {name: string; rows: unknown}[] =
          JSON.parse(await run(false, 1n, () => true, observeResultQueries(queries), JSON.stringify(document)));
        assert.equal(queries.filter(sql => /\bINNER JOIN\b/u.test(sql)).length, 1);
        assert.deepEqual(observed.find(({name}) => name === 'joined')?.rows, [
          {id: 2, left_amount: 22, right_amount: 22}, {id: 1, left_amount: 11, right_amount: 11},
        ]);
        assert.deepEqual(readPaths.slice(readsBefore), [left]);
        assert.deepEqual(open.mock.calls.map(call => call.arguments[0]).filter(path => path !== ':memory:'),
          [physicalSourcePath]);
        assert.equal(statements.get(left)?.length, 2);
      } finally {
        open.mock.restore();
      }
    });
    await t.test('captured DuckDB branches feed TopK and deduplication into the same Result graph', async () => {
      const original = JSON.parse(program);
      const [leftSource, rightSource, , independent] = original.stages;
      const from = (stage: string) => ({result: {stage, result: 'rows'}});
      const output = {rows: {from: 'out', fields: ['id', 'amount']}};
      const ranked = {
        id: 'ranked',
        inputs: {right: from(rightSource.id)},
        steps: [
          {from: 'right', assert_rows: {unique_by: ['id']}, as: 'unique'},
          {top_k: {k: 2, by: [{id: 'desc'}]}, as: 'out'},
        ],
        results: output,
      };
      const deduplicated = {
        id: 'deduplicated',
        inputs: {left: from(leftSource.id), right: from(rightSource.id)},
        steps: [
          {from: 'left', append: {with: 'right'}, as: 'combined'},
          {filter: 'id < 3', as: 'small_ids'},
          {assert_rows: {unique_by: ['id', 'amount']}, as: 'unique_pairs'},
          {dedupe_rows: {by: ['id'], order_by: [{amount: 'asc'}]}, as: 'picked'},
          {sort: [{id: 'asc'}, {amount: 'asc'}], as: 'out'},
        ],
        results: output,
      };
      const partitioned = {
        id: 'partitioned',
        inputs: {left: from(leftSource.id), right: from(rightSource.id)},
        steps: [
          {from: 'left', derive: {cohort: {literal: 1}, score: 'id'}, as: 'left_candidates'},
          {from: 'right', derive: {cohort: {literal: 2}, score: 'id + 10'}, as: 'right_candidates'},
          {from: 'left_candidates', append: {with: 'right_candidates'}, as: 'candidates'},
          {assert_rows: {unique_by: ['score']}, as: 'unique_scores'},
          {top_k_by: {partition_by: ['cohort'], k: 1, by: [{score: 'desc'}]}, as: 'winners'},
          {select: ['id', 'amount'], as: 'winners_only'},
          {sort: [{id: 'asc'}, {amount: 'asc'}], as: 'out'},
        ],
        results: output,
      };
      const combined = {
        id: 'combined',
        inputs: {ranked: from(ranked.id), deduplicated: from(deduplicated.id)},
        steps: [{from: 'ranked', append: {with: 'deduplicated'}, as: 'out'}],
        results: output,
      };
      const document = {...original,
        stages: [leftSource, rightSource, independent, ranked, deduplicated, combined],
        results: Object.fromEntries([independent, ranked, deduplicated, combined]
          .map(({id}) => [id, {from: from(id).result}]))};
      const documentWire = JSON.stringify(document);
      const small = [{id: 1, amount: 11}, {id: 2, amount: 22}];
      const top = [{id: 3, amount: 333}, {id: 2, amount: 222}];
      const readsBefore = readPaths.length;
      const locally = JSON.parse(await run(true, 100n, () => true, noDuckDB, documentWire));
      assert.equal(locally.length, 4);
      assert.deepEqual(Object.fromEntries(locally.map(({name, rows}: {name: string; rows: unknown}) =>
        [name, rows])), {
        [independent.id]: small, [ranked.id]: top, [deduplicated.id]: small,
        [combined.id]: [...top, ...small],
      });
      assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
      let duckdbCalls = 0;
      const mixed = JSON.parse(await run(true, 1n, () => true, (...args) => {
        duckdbCalls++;
        return physicalCompute(...args);
      }, documentWire));
      assert.equal(duckdbCalls, 1);
      assert.deepEqual(mixed, locally);
      assert.deepEqual(readPaths.slice(readsBefore), [left, right, left, right]);

      const partitionedDocument = {...original,
        stages: [leftSource, rightSource, independent, partitioned],
        results: Object.fromEntries([independent, partitioned]
          .map(({id}) => [id, {from: from(id).result}]))};
      const partitionedWire = JSON.stringify(partitionedDocument);
      const readsBeforePartition = readPaths.length;
      const grouped = JSON.parse(await run(true, 100n, () => true, noDuckDB, partitionedWire));
      assert.equal(grouped.length, 2);
      assert.deepEqual(Object.fromEntries(grouped.map(({name, rows}: {name: string; rows: unknown}) =>
        [name, rows])), {
        [independent.id]: small,
        [partitioned.id]: [{id: 2, amount: 22}, {id: 3, amount: 333}],
      });
      assert.deepEqual(readPaths.slice(readsBeforePartition), [left, right]);
    });
    await t.test('case-distinct captured Group keys and counts keep their spelling and order', async t => {
      for (const [path, rows] of [[left, '(3, 22), (2, 11), (1, 11)'], [right, '(3, 222), (2, 111), (1, 111)']]) {
        const database = await DuckDBInstance.create(path);
        const connection = await database.connect();
        try {
          await connection.run('DELETE FROM records');
          await connection.run(`INSERT INTO records VALUES ${rows}`);
        } finally { connection.closeSync(); database.closeSync(); }
      }
      const original = JSON.parse(program);
      const [leftSource, rightSource] = original.stages;
      const from = (stage: string) => ({result: {stage, result: 'rows'}});
      for (const [key, count, collision] of [['K', 'k', false], ['k', 'K', false], ['K', 'k', true]] as const) {
        await t.test(`group by ${key} counts into ${count} (case-distinct input: ${collision})`, async () => {
          const fields = collision ? ['K', 'k'] : [key];
          const reference = key === 'K' ? 'left.amount' : 'right.amount';
          const paired = {
            id: 'paired',
            inputs: {left: from(leftSource.id), right: from(rightSource.id)},
            steps: [{from: 'left', join: {with: 'right', kind: 'inner',
              on: [{left: 'id', right: 'id'}],
              select: collision ? {K: 'left.amount', k: 'right.amount'} : {[key]: reference}}, as: 'out'}],
            results: {rows: {from: 'out', fields}},
          };
          const counted = {
            id: 'counted',
            inputs: {pair: from(paired.id)},
            steps: [{group: {by: [key], aggregates: {[count]: {fn: 'count'}}}, as: 'out'}],
            results: {rows: {from: 'out', fields: [key, count]}},
          };
          const document = JSON.stringify({...original,
            stages: [leftSource, rightSource, paired, counted],
            results: {paired: {from: from(paired.id).result}, counted: {from: from(counted.id).result}}});
          const readsBefore = readPaths.length;
          const local = JSON.parse(await run(true, 100n, () => true, noDuckDB, document));
          const [lower, higher] = key === 'K' ? [11, 22] : [111, 222];
          assert.equal(local.length, 2);
          assert.deepEqual(Object.fromEntries(local.map(({name, rows}: {name: string; rows: unknown}) =>
            [name, rows])), {
            counted: [{[key]: lower, [count]: 2}, {[key]: higher, [count]: 1}],
            paired: collision ? [{K: 22, k: 222}, {K: 11, k: 111}, {K: 11, k: 111}]
              : [{[key]: higher}, {[key]: lower}, {[key]: lower}],
          });
          assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
          const sql: string[] = [];
          const offeredDuckDB = JSON.parse(await run(true, 1n, () => true,
            (memory, rows, bytes, charge, execute, current, start) =>
              physicalCompute(memory, rows, bytes, charge, (begin, command, commit) => execute(begin,
                (...args) => {
                  sql.push(args[0].sql);
                  return command(...args);
                }, commit), current, start), document));
          assert.deepEqual(offeredDuckDB, local);
          assert.deepEqual(readPaths.slice(readsBefore), [left, right, left, right]);
          assert.equal(sql.filter(statement => /\bINNER JOIN\b/iu.test(statement)).length, 1);
          // A fresh JOIN can emit both spellings. Importing them for Group would collide.
          assert.equal(sql.filter(statement => /\bGROUP BY\b/iu.test(statement)).length,
            collision ? 0 : 1, sql.join('\n'));
        });
      }
    });
    await t.test('two consumers read the same bounded Nest of captured DuckDB rows', async t => {
      for (const [path, rows] of [
        [left, '(1, 1), (2, 1), (3, NULL), (4, 2)'],
        [right, '(2, 1), (1, 1), (3, NULL)'],
      ]) {
        const database = await DuckDBInstance.create(path);
        const connection = await database.connect();
        try {
          await connection.run('DELETE FROM records');
          await connection.run(`INSERT INTO records VALUES ${rows}`);
        } finally { connection.closeSync(); database.closeSync(); }
      }
      const original = JSON.parse(program);
      const [parents, children] = original.stages;
      const result = (stage: string) => ({result: {stage, result: 'rows'}});
      const orderedChildren = {
        id: 'ordered_children',
        inputs: {input: result(children.id)},
        from: 'input',
        steps: [{sort: [{id: 'desc'}, {amount: 'asc'}], as: 'out'}],
        results: {rows: {from: 'out', fields: ['id', 'amount']}},
      };
      const nesting = {with: 'children', on: [{left: 'amount', right: 'amount'}],
        into: 'items', fields: [{child: 'id'}], max_items: 2};
      const nested = {
        id: 'nested',
        inputs: {parents: result(parents.id), children: result(orderedChildren.id)},
        from: 'parents',
        steps: [
          {nest: nesting, as: 'grouped'},
          {sort: [{id: 'asc'}], as: 'out'},
        ],
        results: {rows: {from: 'out', fields: ['id', 'amount', 'items']}},
      };
      const consumers = [['first', ['id', 'items']], ['second', ['amount', 'items', 'id']]] as const;
      const document = {...original,
        stages: [parents, children, orderedChildren, nested, ...consumers.map(([id, fields]) => ({
          id, inputs: {input: result(nested.id)}, from: 'input',
          steps: [{select: fields, as: 'out'}], results: {rows: {from: 'out', fields}},
        }))],
        results: {producer: {from: {stage: nested.id, result: 'rows'}},
          ...Object.fromEntries(consumers.map(([id]) => [id, {from: {stage: id, result: 'rows'}}]))},
      };
      const rows = [
        {id: 1, amount: 1, items: [{child: 2}, {child: 1}]},
        {id: 2, amount: 1, items: [{child: 2}, {child: 1}]},
        {id: 3, amount: null, items: []},
        {id: 4, amount: 2, items: []},
      ];
      const readsBefore = readPaths.length;
      const observed = JSON.parse(await run(true, 100n, () => true, noDuckDB, JSON.stringify(document)));
      assert.equal(observed.length, 3);
      assert.deepEqual(Object.fromEntries(observed.map(({name, rows}: {name: string; rows: unknown}) =>
        [name, rows])), {
        first: rows.map(({id, items}) => ({id, items})),
        producer: rows,
        second: rows,
      });
      assert.deepEqual(readPaths.slice(readsBefore), [left, right]);
      await t.test('cancellation during a bounded Nest returns the same DuckDB captures', async () => {
        const readsBeforeStop = readPaths.length;
        const stopped = JSON.parse(await run(true, 100n, () => true, noDuckDB,
          JSON.stringify(document), '', undefined, undefined, undefined, 3));
        assert.deepEqual(stopped, {
          stopped_task: 3, completed: [0, 1, 2], closed: true, settled: true,
        });
        assert.deepEqual(readPaths.slice(readsBeforeStop), [left, right]);
      });
      await t.test('Nest item refusal stops both consumers and returns captured holds', async () => {
        nesting.max_items = 1;
        const readsBeforeRefusal = readPaths.length;
        const refused = JSON.parse(await run(true, 100n, () => true, noDuckDB, JSON.stringify(document)));
        assert.deepEqual(refused, {
          failed_task: 3, failure: 'nest.item_limit', parent_row: 0,
          completed: [0, 1, 2], closed: true, settled: true,
        });
        assert.deepEqual(readPaths.slice(readsBeforeRefusal), [left, right]);
      });
    });
  } finally { await rm(directory, {recursive: true, force: true}); }
});
