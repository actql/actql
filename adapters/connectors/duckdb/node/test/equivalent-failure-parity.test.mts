import test from 'node:test';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DuckDBInstance} from '@duckdb/node-api';
import {retainedCase, workloads} from
  '../../../../../benchmarks/retained-results/fixtures.mjs';
import {runEquivalentObligations} from
  '../bench/equivalent-obligations.mjs';
import {runRetainedComparator} from '../bench/retained-comparator.mjs';

type Fixture = ReturnType<typeof retainedCase>;
type Failure = NodeJS.ErrnoException & {cause?: NodeJS.ErrnoException; examplePhase?: string};
type Refusal = (error: Failure) => boolean;

const root = new URL('../../../../../', import.meta.url);
const run = promisify(execFile);
const text = (path: string) => readFile(new URL(path, root), 'utf8');
let contracts: {adoptedText: string; query: string; evidence: string};

test.before(async () => {
  for (const target of [
    'benchmark_obligations',
    'connectors/duckdb/host_node',
    'retained_host_bridge',
    'process_host_bridge',
    'connectors_builtin_node',
    'physical_strategy_example',
    'physical_task_manifest_example',
  ]) {
    await run('moon', ['build', '--target', 'js', '--release', `src/${target}`], {
      cwd: fileURLToPath(root),
    });
  }
  contracts = {
    adoptedText: await text(
      'adapters/connectors/duckdb/node/contracts/adopted-relation.json',
    ),
    query: await text('spec/contracts/actql-query-acquisition.json'),
    evidence: await text(
      'spec/contracts/actql-query-process-evidence.json',
    ),
  };
});

async function source(directory: string, fixture: Fixture) {
  const database = join(directory, 'source.duckdb');
  await run(process.execPath, [
    fileURLToPath(new URL('../bench/create-retained-source.mjs', import.meta.url)),
    database,
    fixture.workload,
    fixture.layout,
    String(fixture.rows),
  ]);
  return database;
}

async function update(database: string, sql: string) {
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run(sql);
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
}

async function assertOnlySourceRemains(directory: string) {
  assert.deepEqual(await readdir(directory), ['source.duckdb']);
}

async function assertBothReject(fixture: Fixture, database: string, directory: string, {
  equivalent = error => error.code === 'MoonBitHostFailure',
  product = error => error.code === 'ExecutionFailed' &&
    error.cause?.code === 'MoonBitHostFailure',
}: {equivalent?: Refusal; product?: Refusal} = {}) {
  await assert.rejects(
    runEquivalentObligations(fixture, database, directory),
    equivalent,
  );
  await assertOnlySourceRemains(directory);
  await assert.rejects(
    runRetainedComparator(fixture, contracts, database, directory),
    product,
  );
  await assertOnlySourceRemains(directory);
}

test('both native legs ignore invalid values outside the received result', async () => {
  const fixture = retainedCase(workloads[0], 'narrow', 100);
  const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
  try {
    const database = await source(directory, fixture);
    await update(database,
      "UPDATE records SET payload = 'Infinity'::DOUBLE WHERE id = 0");
    const equivalent = await runEquivalentObligations(fixture, database, directory);
    assert.equal(equivalent.stages.at(-1)!.cid, fixture.identity().rowsCid);
    await assertOnlySourceRemains(directory);
    await runRetainedComparator(fixture, contracts, database, directory);
    await assertOnlySourceRemains(directory);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});

test('both legs enforce the record guard on returned rows',
  async () => {
    const fixture = retainedCase(workloads[2], 'text-1024', 100);
    const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
    try {
      const database = await source(directory, fixture);
      // Each physical string is within the 2 KiB cell bound. Its containing
      // record exceeds the logical top-level value ceiling, so acquisition
      // must finish admitting the returned rows before reporting the guard.
      await update(database,
        "UPDATE records SET payload = repeat('x', 2048) WHERE id = 0");
      await assertBothReject(fixture, database, directory);
    } finally {
      await rm(directory, {recursive: true, force: true});
    }
  });

test('both legs let a later invalid value precede a deferred record guard',
  async () => {
    const fixture = retainedCase(workloads[2], 'text-1024', 100);
    const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
    try {
      const database = await source(directory, fixture);
      await update(database,
        "UPDATE records SET payload = repeat('x', 2048) WHERE id = 0");
      await update(database,
        "UPDATE records SET id = 'Infinity'::DOUBLE WHERE id = 99");
      await assertBothReject(fixture, database, directory);
    } finally {
      await rm(directory, {recursive: true, force: true});
    }
  });

test('both native legs enforce the row guard on the received result',
  async () => {
    const fixture = retainedCase(workloads[2], 'narrow', 100);
    for (const id of [-1, 100]) {
      const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
      try {
        const database = await source(directory, fixture);
        await update(database, `INSERT INTO records VALUES (${id}, 100)`);
        if (id < 0) {
          const equivalent = await runEquivalentObligations(fixture, database, directory);
          assert.equal(equivalent.stages.at(-1)!.cid, fixture.identity().rowsCid);
          await assertOnlySourceRemains(directory);
          await runRetainedComparator(fixture, contracts, database, directory);
          await assertOnlySourceRemains(directory);
        } else {
          await assertBothReject(fixture, database, directory, {
            product: error => error.code === 'ExecutionFailed' &&
              error.cause?.code === 'SourceRows' && error.examplePhase === 'execute',
          });
        }
      } finally {
        await rm(directory, {recursive: true, force: true});
      }
    }
  });

test('both legs reject join expansion before the final count', async () => {
  const fixture = retainedCase(workloads[1], 'narrow', 100);
  const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
  try {
    const database = await source(directory, fixture);
    await update(database, 'UPDATE records SET id = 0');
    await assertBothReject(fixture, database, directory, {
      equivalent: error => error.message!.includes('join output guard'),
      product: error => error.code === 'ERR_ASSERTION' &&
        error.message!.includes('"failure":"Rows"'),
    });
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});
