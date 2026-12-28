import test from 'node:test';
import assert from 'node:assert/strict';
import {DuckDBAppender, DuckDBConnection} from '@duckdb/node-api';
import {provisionComputeDatabase} from './compute-database.fixture.mjs';

import type {PhysicalScalar} from '../physical-values.mjs';
import type {SourceChunk, SourceSession} from '../source-acquisition.mjs';

// The appender-only probes leave chargeTransfer absent, so unexpected transport still fails.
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

test('resident appender commits exact rows and rejects swallowed partial input', async t => {
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_0(id DOUBLE, text VARCHAR)', [], discard));
    const imported = await db.run(limits, async session => {
      const writer = await session.openResidentAppender('resident_0', 2);
      writer.append([{type: {id: 'DOUBLE'}, value: '3ff0000000000000'},
        {type: {id: 'VARCHAR'}, value: '日本語'}]);
      writer.append([{type: {id: 'DOUBLE'}, value: null},
        {type: {id: 'VARCHAR'}, value: '日本語'}]);
      writer.flush();
      writer.finish();
    });
    assert.equal(imported.usage.appendedRows, 2);
    const ordered = await db.run(limits, session =>
      collect(session, 'SELECT coalesce(text, \'\') FROM main.resident_0 ORDER BY rowid'));
    assert.deepEqual(ordered.value, ['日本語', '日本語']);
    await assert.rejects(db.run(limits, async session => {
      await session.command('CREATE TABLE main.resident_1(id DOUBLE)', [], discard);
      const writer = await session.openResidentAppender('resident_1', 1);
      try { writer.append([{type: {id: 'VARCHAR'}, value: 'wrong'}]); }
      catch { /* A swallowed native transport failure still aborts the task. */ }
    }), {code: 'ImportPhysicalType'});
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_1(id DOUBLE)', [], discard));

    await t.test('a partially received second input rolls back both inputs without starting the join', async t => {
      const run = t.mock.method(DuckDBConnection.prototype, 'run');
      const extract = t.mock.method(DuckDBConnection.prototype, 'extractStatements');
      const left = 'CREATE TABLE resident_2(id DOUBLE)';
      const right = 'CREATE TABLE resident_3(id DOUBLE)';
      let received = 0;
      let refusal: unknown;
      const settlements: boolean[] = [];
      await assert.rejects(db.run(limits, async session => {
        await session.command(left, [], discard);
        await session.command(right, [], discard);
        const first = await session.openResidentAppender('resident_2', 1);
        first.append([{type: {id: 'DOUBLE'}, value: '3ff0000000000000'}]);
        first.finish();
        const second = await session.openResidentAppender('resident_3', 1);
        second.append([{type: {id: 'DOUBLE'}, value: '4000000000000000'}]);
        second.flush();
        received = session.usage().appendedRows;
        try {
          second.append([{type: {id: 'VARCHAR'}, value: 'invalid second input'}]);
        } catch (cause) {
          refusal = cause;
          // Even if the caller catches the refusal, the Session must roll back.
          return;
        }
        await session.command('SELECT * FROM resident_2 CROSS JOIN resident_3', [], discard);
      }, undefined, {
        started() {}, chargeTransfer() {}, settled(value) { settlements.push(value); },
      }), cause => cause === refusal && (cause as {code?: string})?.code === 'ImportPhysicalType');
      assert.equal(received, 2);
      assert.deepEqual(extract.mock.calls.map(call => call.arguments[0]), [left, right]);
      assert.deepEqual(run.mock.calls.map(call => call.arguments[0]), ['BEGIN TRANSACTION', 'ROLLBACK']);
      assert.deepEqual(settlements, [true]);
      await db.run(limits, async session => {
        await session.command(left, [], discard);
        await session.command(right, [], discard);
      });
    });
  } finally { await db.close(); }
});

test('resident scalar batches stop after cancellation and roll back staged rows', async () => {
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE resident_0(id DOUBLE, text VARCHAR)', [], discard));
    const controller = new AbortController();
    const charges: number[] = [];
    await assert.rejects(db.run(limits, async session => {
      const writer = await session.openResidentAppender('resident_0', 2);
      assert.equal(writer.scalarColumnCount, 2);
      writer.appendScalarRows([{id: 1, text: 'é'}, {id: 2, text: 'later'}], ['id', 'text']);
    }, controller.signal, {
      started() {},
      chargeTransfer(bytes) { charges.push(bytes); controller.abort(); },
      settled(confirmed) { assert.equal(confirmed, true); },
    }), {code: 'Cancelled'});
    assert.deepEqual(charges, [35]);
    const remaining = await db.run(limits, session => collect(session, 'SELECT text FROM resident_0'));
    assert.deepEqual(remaining.value, []);
  } finally { await db.close(); }
});

test('unawaited appender acquisition settles and closes before the connection', async t => {
  const events: string[] = [];
  const settled: boolean[] = [];
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  let release!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  const createAppender = DuckDBConnection.prototype.createAppender;
  const closeAppender = DuckDBAppender.prototype.closeSync;
  const closeConnection = DuckDBConnection.prototype.closeSync;
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_0(id INTEGER)', [], discard));
    t.mock.method(DuckDBConnection.prototype, 'createAppender', async function (this: DuckDBConnection, ...args: Parameters<DuckDBConnection['createAppender']>) {
      events.push('acquiring');
      await gate;
      const appender = await createAppender.apply(this, args);
      events.push('acquired');
      return appender;
    });
    t.mock.method(DuckDBAppender.prototype, 'closeSync', function (this: DuckDBAppender) {
      events.push('appender-closed');
      return closeAppender.call(this);
    });
    t.mock.method(DuckDBConnection.prototype, 'closeSync', function (this: DuckDBConnection) {
      events.push('connection-closed');
      return closeConnection.call(this);
    });
    let finished = false;
    const operation = db.run(limits, session => {
      session.openResidentAppender('resident_0', 1).catch(() => {});
      return 'must not commit';
    }, undefined, {started() {}, settled(value) { settled.push(value); }} as ResidentAccounting);
    operation.then(() => { finished = true; }, () => { finished = true; });
    while (!events.includes('acquiring')) await new Promise<void>(resolve => setImmediate(resolve));
    await new Promise<void>(resolve => setImmediate(resolve));
    assert.equal(finished, false);
    assert.deepEqual(events, ['acquiring']);
    assert.deepEqual(settled, []);
    release();
    await assert.rejects(operation, {code: 'UnawaitedCommand'});
    assert.deepEqual(events, ['acquiring', 'acquired', 'appender-closed', 'connection-closed']);
    assert.deepEqual(settled, [true]);
  } finally {
    release();
    await db.close();
  }
});

test('failed body retains a late appender until acquisition and cleanup settle', async t => {
  const events: string[] = [];
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  let release!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  const createAppender = DuckDBConnection.prototype.createAppender;
  const closeAppender = DuckDBAppender.prototype.closeSync;
  const closeConnection = DuckDBConnection.prototype.closeSync;
  const primary = new Error('body failed');
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_0(id INTEGER)', [], discard));
    t.mock.method(DuckDBConnection.prototype, 'createAppender', async function (this: DuckDBConnection, ...args: Parameters<DuckDBConnection['createAppender']>) {
      events.push('acquiring');
      await gate;
      const appender = await createAppender.apply(this, args);
      events.push('acquired');
      return appender;
    });
    t.mock.method(DuckDBAppender.prototype, 'closeSync', function (this: DuckDBAppender) {
      events.push('appender-closed');
      return closeAppender.call(this);
    });
    t.mock.method(DuckDBConnection.prototype, 'closeSync', function (this: DuckDBConnection) {
      events.push('connection-closed');
      return closeConnection.call(this);
    });
    let finished = false;
    const operation = db.run(limits, session => {
      session.openResidentAppender('resident_0', 1).catch(() => {});
      throw primary;
    });
    operation.then(() => { finished = true; }, () => { finished = true; });
    while (!events.includes('acquiring')) await new Promise<void>(resolve => setImmediate(resolve));
    await new Promise<void>(resolve => setImmediate(resolve));
    assert.equal(finished, false);
    assert.deepEqual(events, ['acquiring']);
    release();
    await assert.rejects(operation, error => error === primary);
    assert.deepEqual(events, ['acquiring', 'acquired', 'appender-closed', 'connection-closed']);
  } finally {
    release();
    await db.close();
  }
});

test('caught falsy appender acquisition failure still aborts the session', async t => {
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  try {
    for (const reason of [undefined, null, false, 0, '']) {
      t.mock.method(DuckDBConnection.prototype, 'createAppender', async () => { throw reason; });
      let rejected = false;
      try {
        await db.run(limits, async session => {
          try { await session.openResidentAppender('resident_0', 1); }
          catch (error) { assert.equal(error, reason); }
        });
      } catch (error) { rejected = true; assert.equal(error, reason); }
      assert.equal(rejected, true);
      t.mock.reset();
    }
  } finally { await db.close(); }
});

test('cancelled appender acquisition waits for the late handle and closes it', async t => {
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  const controller = new AbortController();
  let release!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  const createAppender = DuckDBConnection.prototype.createAppender;
  const closeAppender = DuckDBAppender.prototype.closeSync;
  let acquired = false;
  let closed = 0;
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_0(id INTEGER)', [], discard));
    t.mock.method(DuckDBConnection.prototype, 'createAppender', async function (this: DuckDBConnection, ...args: Parameters<DuckDBConnection['createAppender']>) {
      await gate;
      const appender = await createAppender.apply(this, args);
      acquired = true;
      return appender;
    });
    t.mock.method(DuckDBAppender.prototype, 'closeSync', function (this: DuckDBAppender) {
      closed++;
      return closeAppender.call(this);
    });
    let finished = false;
    const operation = db.run(limits, session => {
      session.openResidentAppender('resident_0', 1).catch(() => {});
      controller.abort();
    }, controller.signal);
    operation.then(() => { finished = true; }, () => { finished = true; });
    await new Promise<void>(resolve => setImmediate(resolve));
    assert.equal(finished, false);
    release();
    await assert.rejects(operation, {code: 'Cancelled'});
    assert.equal(acquired, true);
    assert.equal(closed, 1);
  } finally {
    release();
    await db.close();
  }
});

test('failed appender close retains cleanup responsibility for retry', async t => {
  const settled: boolean[] = [];
  const db = await provisionComputeDatabase(limits, {started() {}, settled() {}});
  const closeAppender = DuckDBAppender.prototype.closeSync;
  let failOnce = true;
  let closed = 0;
  try {
    await db.run(limits, session =>
      session.command('CREATE TABLE main.resident_0(id INTEGER)', [], discard));
    t.mock.method(DuckDBAppender.prototype, 'closeSync', function (this: DuckDBAppender) {
      if (failOnce) { failOnce = false; throw new Error('injected appender close failure'); }
      closed++;
      return closeAppender.call(this);
    });
    let failure!: Readonly<{code: string; cleanupPending: boolean}>;
    try {
      await db.run(limits, async session => {
        await session.openResidentAppender('resident_0', 1);
      }, undefined, {started() {}, settled(value) { settled.push(value); }} as ResidentAccounting);
    } catch (error) { failure = error as typeof failure; }
    assert.equal(failure.code, 'UnclosedAppender');
    assert.equal(failure.cleanupPending, true);
    assert.deepEqual(settled, [false]);
    assert.equal(closed, 0);
    assert.equal(db.status().pending, true);
    await db.close();
    assert.deepEqual(settled, [false, true]);
    assert.equal(closed, 1);
  } finally {
    if (db.status().pending) await db.close();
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
