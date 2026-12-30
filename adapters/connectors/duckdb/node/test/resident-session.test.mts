import test from 'node:test';
import assert from 'node:assert/strict';
import {DuckDBConnection} from '@duckdb/node-api';
import {provisionComputeDatabase} from './compute-database.fixture.mjs';

import type {PhysicalScalar} from '../physical-values.mjs';
import type {SourceSession} from '../source-acquisition.mjs';

type ResidentAccounting = NonNullable<Parameters<Awaited<ReturnType<typeof provisionComputeDatabase>>['run']>[3]>;

const limits = Object.freeze({
  maxRows: 10000, maxCells: 100000, maxTransportBytes: 2000000,
  maxSqlBytes: 10000, maxParameters: 100, maxColumns: 20,
  memoryBytes: 128 * 1024 * 1024, threads: 1,
});
const discard = () => {};

test('a swallowed falsy receiver failure rolls back resident publication', async () => {
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  try {
    for (const reason of [undefined, null, false, 0, '']) {
      let rejected = false;
      try {
        await db.run(limits, async session => {
          await session.command('CREATE TABLE failed_output(i INTEGER)', [], discard);
          try {
            await session.command('SELECT 1 AS i', [], () => { throw reason; });
          } catch (error) { assert.equal(error, reason); }
        });
      } catch (error) { rejected = true; assert.equal(error, reason); }
      assert.equal(rejected, true);
      // The table must not have committed, and the environment remains usable.
      await db.run(limits, async session => {
        await session.command('CREATE TABLE failed_output(i INTEGER)', [], discard);
        await session.command('DROP TABLE failed_output', [], discard);
      });
    }
  } finally { await db.close(); }
});

test('resident output holding keeps its session until failure or cancellation rolls it back', async t => {
  for (const mode of ['refusal', 'cancellation'] as const) {
    await t.test(mode, async t => {
      const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
      const run = t.mock.method(DuckDBConnection.prototype, 'run');
      const close = t.mock.method(DuckDBConnection.prototype, 'closeSync');
      const entered = Promise.withResolvers<void>();
      const release = Promise.withResolvers<void>();
      const controller = new AbortController();
      const refusal = new Error('Original output holding was refused');
      const settlements: boolean[] = [];
      let frames = 0;
      let published = false;
      const operation = db.run({...limits, maxChunkRows: 1}, async session => {
        await session.command('CREATE TEMP TABLE provisional AS SELECT i FROM range(2) t(i)', [], discard);
        await session.command('SELECT i FROM provisional ORDER BY i', [], async frame => {
          frames += frame.rowCount;
          entered.resolve();
          await release.promise;
          if (mode === 'refusal') throw refusal;
        });
      }, controller.signal, {
        started() {}, chargeTransfer() {}, settled(value) { settlements.push(value); },
      }).then(result => { published = true; return result; });
      const rejected = assert.rejects(operation,
        mode === 'refusal' ? (cause: unknown) => cause === refusal : {code: 'Cancelled'});
      // A failure before the holder receives the first row must fail this case.
      rejected.catch(() => {});
      const statements = () => run.mock.calls.map(call => call.arguments[0]);
      try {
        await Promise.race([entered.promise, operation]);
        assert.equal(frames, 1);
        if (mode === 'cancellation') controller.abort();
        assert.equal(db.status().busy, true);
        assert.deepEqual(settlements, []);
        assert.equal(close.mock.callCount(), 0);
        assert.equal(published, false);
        assert.deepEqual(statements(), ['BEGIN TRANSACTION']);

        release.resolve();
        await rejected;
        assert.equal(frames, 1);
        assert.equal(published, false);
        assert.deepEqual(statements(), ['BEGIN TRANSACTION', 'ROLLBACK']);
        assert.deepEqual(settlements, [true]);
        assert.equal(close.mock.callCount(), 1);
        assert.equal(db.status().busy, false);
        await db.run(limits, async session => {
          await session.command('CREATE TEMP TABLE provisional AS SELECT 42 AS i', [], discard);
          assert.deepEqual(await collect(session, 'SELECT i FROM provisional'), ['42']);
        });
      } finally {
        release.resolve();
        await operation.catch(() => {});
        await db.close();
      }
    });
  }
});

const collect = async (session: SourceSession, sql: string) => {
  const values: PhysicalScalar[] = [];
  await session.command(sql, [], chunk => values.push(...chunk.columns[0]));
  return values;
};

test('resident provider separates environment capacity from task settlement', async () => {
  const events: (string | boolean)[] = [];
  const db = await provisionComputeDatabase(limits, {
    started: () => events.push('reserve'), settled: value => events.push(value),
  });
  try {
    await db.run(limits, async session => {
      await session.command('CREATE TABLE x(id INTEGER)', [], discard);
      await session.command('INSERT INTO x VALUES (3), (1), (3), (2)', [], discard);
    });
    const a = await db.run(limits, async session => {
      await session.command('CREATE TABLE a AS SELECT id FROM x WHERE id > 2', [], discard);
      return collect(session, 'SELECT id FROM a');
    });
    assert.deepEqual(a.value, ['3', '3']);
    assert.deepEqual(events, ['reserve']);
    // Provisional B is rolled back; already committed A is not rolled back.
    await assert.rejects(db.run(limits, async session => {
      await session.command('CREATE TABLE b AS SELECT id FROM x', [], discard);
      throw new Error('guard failed');
    }), /guard failed/);
    const c = await db.run(limits, session => collect(session, 'SELECT id FROM a WHERE id > 1'));
    assert.deepEqual(c.value, ['3', '3']);
    assert.equal(db.status().live, true);
    // A second CREATE succeeding proves failed B did not publish its table.
    await db.run(limits, session => session.command('CREATE TABLE b(id INTEGER)', [], discard));
    await db.run(limits, session => session.command('DROP TABLE b', [], discard));
    await db.run(limits, session => session.command('CREATE TABLE b(id INTEGER)', [], discard));
    assert.deepEqual(events, ['reserve']);
  } finally { await db.close(); }
  assert.deepEqual(events, ['reserve', true]);
  await assert.rejects(db.run(limits, discard), { code: 'SessionClosed' });
});

test('resident provider rejects changed profiles and retains busy cleanup responsibility', async () => {
  const events: (string | boolean)[] = [];
  const db = await provisionComputeDatabase(limits, {
    started: () => events.push('reserve'), settled: value => events.push(value),
  });
  await assert.rejects(db.run({ ...limits, memoryBytes: limits.memoryBytes / 2 }, discard),
    { code: 'EnvironmentMismatch' });
  let release!: () => void;
  let entered!: () => void;
  const ready = new Promise<void>(resolve => { entered = resolve; });
  const wait = new Promise<void>(resolve => { release = resolve; });
  const task = db.run(limits, async () => { entered(); await wait; });
  await ready;
  await assert.rejects(db.run(limits, discard), { code: 'ConcurrentCommand' });
  await assert.rejects(db.close(), { code: 'CleanupInProgress' });
  assert.deepEqual(events, ['reserve', false]);
  assert.equal(db.status().pending, true);
  release();
  await task;
  await db.close();
  assert.deepEqual(events, ['reserve', false, true]);
});
