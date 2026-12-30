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

type Fixture = ReturnType<typeof retainedCase>;
type Failure = NodeJS.ErrnoException;
type Refusal = (error: Failure) => boolean;

const root = new URL('../../../../../', import.meta.url);
const run = promisify(execFile);
test.before(async () => {
  await run('moon', ['build', '--target', 'js', '--release', 'src/benchmark_obligations', 'src/remote_coordinator_abi'], {
    cwd: fileURLToPath(root),
  });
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

async function assertEquivalentReject(fixture: Fixture, database: string, directory: string,
  issue: Refusal = error => error.code === 'MoonBitHostFailure') {
  await assert.rejects(runEquivalentObligations(fixture, database, directory), issue);
  await assertOnlySourceRemains(directory);
}

test('equivalent obligations ignore invalid values outside the received result', async () => {
  const fixture = retainedCase(workloads[0], 'narrow', 100);
  const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
  try {
    const database = await source(directory, fixture);
    await update(database,
      "UPDATE records SET payload = 'Infinity'::DOUBLE WHERE id = 0");
    const equivalent = await runEquivalentObligations(fixture, database, directory);
    assert.equal(equivalent.stages.at(-1)!.cid, fixture.identity().rowsCid);
    await assertOnlySourceRemains(directory);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});

test('equivalent obligations enforce the record guard on returned rows',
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
      await assertEquivalentReject(fixture, database, directory);
    } finally {
      await rm(directory, {recursive: true, force: true});
    }
  });

test('equivalent obligations let a later invalid value precede a deferred record guard',
  async () => {
    const fixture = retainedCase(workloads[2], 'text-1024', 100);
    const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
    try {
      const database = await source(directory, fixture);
      await update(database,
        "UPDATE records SET payload = repeat('x', 2048) WHERE id = 0");
      await update(database,
        "UPDATE records SET id = 'Infinity'::DOUBLE WHERE id = 99");
      await assertEquivalentReject(fixture, database, directory);
    } finally {
      await rm(directory, {recursive: true, force: true});
    }
  });

test('equivalent obligations enforce the row guard on the received result',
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
        } else {
          await assertEquivalentReject(fixture, database, directory);
        }
      } finally {
        await rm(directory, {recursive: true, force: true});
      }
    }
  });

test('equivalent obligations reject join expansion before the final count', async () => {
  const fixture = retainedCase(workloads[1], 'narrow', 100);
  const directory = await mkdtemp(join(tmpdir(), 'actql-failure-parity-'));
  try {
    const database = await source(directory, fixture);
    await update(database, 'UPDATE records SET id = 0');
    await assertEquivalentReject(fixture, database, directory, error => error.message!.includes('join output guard'));
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});
