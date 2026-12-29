import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, realpath, rm, stat, writeFile } from 'node:fs/promises';
import {tmpdir} from 'node:os';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { fork, spawnSync, type ChildProcess } from 'node:child_process';
import { DuckDBInstance, DuckDBPreparedStatement, DuckDBConnection } from '@duckdb/node-api';
import { withAdmittedSourceDatabase, DuckDBTransportError } from '../session.mjs';
import {withComputeDatabase} from './compute-database.fixture.mjs';
import {bindCooperativeDuckDBCompute} from '../cooperative-compute.mjs';
import {type DuckDBCapacityRuntime, computePhysicalCapacity} from '../physical-capacity.mjs';
import {physicalJsonScalarBytes} from '../physical-values.mjs';

import type {PhysicalScalar} from '../physical-values.mjs';
import type {SourceAccounting, SourceChunk, SourceLimits, SourceParameters, SourceSession} from '../source-acquisition.mjs';

type Usage = ReturnType<SourceSession['usage']>;
type CleanupStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type SessionFailure = Error & Readonly<{
  code: string; primaryFailure: unknown; cleanupErrors: readonly unknown[]; cleanupPending: boolean;
  cleanupHandle: Readonly<{status(): CleanupStatus; retry(): Promise<CleanupStatus>}>;
}>;

const limits = Object.freeze({
  maxRows: 10000, maxCells: 100000, maxTransportBytes: 2000000,
  maxSqlBytes: 10000, maxParameters: 100, maxColumns: 20,
  memoryBytes: 128 * 1024 * 1024, threads: 1,
});
const capacityRuntime: DuckDBCapacityRuntime = await import(new URL(
  '../../../../../_build/js/release/build/connectors/duckdb/host_node/host_node.js', import.meta.url).href);
const discard = () => {};
async function rows(session: SourceSession, sql: string, parameters: SourceParameters = []) {
  const result: PhysicalScalar[][] = [];
  await session.command(sql, parameters, chunk => {
    for (let r = 0; r < chunk.rowCount; r++) result.push(chunk.columns.map(column => column[r]));
  });
  return result;
}
const hasCode = (code: string) => (error: unknown) => (error as SessionFailure).code === code;

test('selected DuckDB Source loads the pinned Session without the Compute Host', () => {
  const loader = new URL('../native-runtime.mjs', import.meta.url).href;
  const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import {registerHooks} from 'node:module';
    let physicalDependency = false;
    registerHooks({resolve(specifier, context, next) {
      const module = next(specifier, context);
      assert.equal(module.url.endsWith('/duckdb/node/host.mjs'), false);
      if (specifier === '@duckdb/node-api') physicalDependency = true;
      return module;
    }});
    const {loadInstalledEngine} = await import(${JSON.stringify(loader)});
    assert.equal(physicalDependency, false);
    const engine = await loadInstalledEngine();
    assert.equal(typeof engine.read, 'function');
    assert.equal(typeof engine.compute, 'function');
    assert.equal(physicalDependency, true);
  `], {encoding: 'utf8', timeout: 30000});
  assert.equal(child.status, 0, child.stdout + child.stderr);
});

test('native file grants permit exact files while external access remains disabled', async () => {
  const directory = await mkdtemp(join(tmpdir(), "actql-file-grant-'"));
  const allowed = join(directory, 'allowed.json'), denied = join(directory, 'denied.json');
  try {
    await writeFile(allowed, '[{"id":1},{"id":2}]');
    await writeFile(denied, '[{"id":3}]');
    const query = 'SELECT id FROM read_json(?, columns={id: \'DOUBLE\'}, format=\'array\')';
    const parameter = (path: string) => [{type: {id: 'VARCHAR'}, value: path}];
    const result = await withComputeDatabase(limits, async session => {
      assert.deepEqual(await rows(session, "SELECT current_setting('enable_external_access')"), [[false]]);
      assert.deepEqual(
        await rows(session, "SELECT current_setting('default_collation')"),
        [['binary']],
      );
      return rows(session, query, parameter(allowed));
    }, undefined, undefined, [allowed]);
    assert.deepEqual(result.value, [['3ff0000000000000'], ['4000000000000000']]);
    const direct = await withComputeDatabase(limits, async session => {
      await session.createFileView(
        "CREATE TEMP VIEW admitted AS SELECT id FROM read_json(?, columns={id: 'DOUBLE'}, format='array')",
        allowed,
        discard,
      );
      return rows(session, 'SELECT id FROM admitted ORDER BY id');
    }, undefined, undefined, [allowed]);
    assert.deepEqual(direct.value, [
      ['3ff0000000000000'],
      ['4000000000000000'],
    ]);
    await assert.rejects(withComputeDatabase(limits, session =>
      session.createFileView(
        "CREATE TEMP VIEW denied AS SELECT id FROM read_json(?, columns={id: 'DOUBLE'}, format='array')",
        denied,
        discard,
      ), undefined, undefined, [allowed]), hasCode('InvalidFileView'));
    await assert.rejects(withComputeDatabase(limits, session =>
      session.createFileView('SELECT * FROM read_json(?)', allowed, discard),
    undefined, undefined, [allowed]), hasCode('InvalidFileView'));
    await assert.rejects(withComputeDatabase(limits, session => rows(session, query, parameter(denied)),
      undefined, undefined, [allowed]), /Permission Error/);
    await assert.rejects(withComputeDatabase(limits, session => rows(session, query, parameter(allowed))),
      /Permission Error/);
    for (const grants of [['relative'], ['https://example.test/data'], [allowed, allowed, allowed], [directory + '/*']]) {
      await assert.rejects(withComputeDatabase(limits, () => { throw Error('must not start'); },
        undefined, undefined, grants), {code: 'InvalidInputFileGrant'});
    }
  } finally { await rm(directory, {recursive: true, force: true}); }
});

test('a source vector and its delivered frame fit the admitted container bytes together', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-duckdb-containers-'));
  const path = join(directory, 'source.duckdb');
  try {
    const database = await DuckDBInstance.create(path);
    try {
      const connection = await database.connect();
      try {
        await connection.run('CREATE TABLE source AS SELECT i, i + 10 AS j FROM range(2) t(i)');
      } finally { connection.closeSync(); }
    } finally { database.closeSync(); }
    const bounded = {...limits, maxChunkRows: 2, maxChunkBytes: 2048};
    // Four cells in the vector, four in its delivered frame, and two fields.
    const exact = 2_560;
    const read = await withAdmittedSourceDatabase(path, {...bounded, maxContainerBytes: exact},
      session => rows(session, 'SELECT i, j FROM source ORDER BY i'));
    assert.deepEqual(read.value, [['0', '10'], ['1', '11']]);
    let received = 0;
    await assert.rejects(withAdmittedSourceDatabase(path, {...bounded, maxContainerBytes: exact - 1},
      session => session.command('SELECT i, j FROM source ORDER BY i', [], () => { received++; })),
    hasCode('ContainerCapacity'));
    assert.equal(received, 0);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});

test('a large source row travels alone within the original cumulative transport bytes', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-duckdb-large-source-row-'));
  const path = join(directory, 'source.duckdb');
  try {
    (await DuckDBInstance.create(path)).closeSync();
    const fields = [{name: 'body', type: {id: 'VARCHAR'}}];
    const large = 'x'.repeat(1_000_001);
    const wireBytes = (value: unknown) => Buffer.byteLength(JSON.stringify(value) + '\n', 'utf8');
    const exact = wireBytes({parameters: []}) + wireBytes({fields}) +
      wireBytes({rowCount: 1, columns: [[large]]});
    const bounded = {...limits, maxChunkRows: 128, maxChunkBytes: 1_000_000,
      maxTransportBytes: exact, maxSingleRowBytes: exact, maxContainerBytes: 256_000};
    const sql = "SELECT repeat('x', 1000001) AS body";
    const accepted = await withAdmittedSourceDatabase(path, bounded, session => rows(session, sql));
    assert.equal(accepted.usage.transportBytes, exact);
    assert.deepEqual(accepted.value, [[large]]);
    let delivered = 0;
    await assert.rejects(withAdmittedSourceDatabase(path, {...bounded, maxTransportBytes: exact - 1, maxSingleRowBytes: exact - 1},
      session => session.command(sql, [], () => {delivered++;})), hasCode('TransportBytes'));
    assert.equal(delivered, 0);

    const frameRows: number[] = [];
    await withAdmittedSourceDatabase(path, {...bounded, maxTransportBytes: limits.maxTransportBytes, maxSingleRowBytes: limits.maxTransportBytes},
      session => session.command("SELECT repeat('x', CASE WHEN i = 2 THEN 1000001 ELSE 1 END) AS body FROM range(5) t(i)",
        [], frame => {frameRows.push(frame.rowCount);}));
    assert.deepEqual(frameRows, [2, 1, 2]);
    const scratch = computePhysicalCapacity({...bounded, maxTransportBytes: 10_000_000, maxSingleRowBytes: 10_000_000}, capacityRuntime);
    assert.equal(scratch.scratchBytes, 80_000_000n + 256_000n + 40_000n);
  } finally { await rm(directory, {recursive: true, force: true}); }
});

test('physical JSON scalar measurement matches the independent serializer', () => {
  for (const value of [null, true, false, '', 'ascii', '"\\', '\0\b\t\n\f\r\u001f',
    'á𐐷漢', '\ud800a\udc00', 'non ASCII\0"\\é'.repeat(1024)]) {
    assert.equal(physicalJsonScalarBytes(value), Buffer.byteLength(JSON.stringify(value), 'utf8'));
  }
});

test('falsy receiver and body failures cannot become successful sessions', async () => {
  for (const reason of [undefined, null, false, 0, '']) {
    for (const deadline of [false, true]) {
      const signal = deadline ? new AbortController().signal : undefined;
      const settings = deadline ? {...limits, cancelWaitMs: 10} : limits;
      for (const caught of [false, true]) {
        let rejected = false;
        try {
          await withComputeDatabase(settings, async session => {
            if (!caught) throw reason;
            try {
              await session.command('SELECT 1 AS i', [], () => { throw reason; });
            } catch (error) { assert.equal(error, reason); }
            return 'must-not-publish';
          }, signal);
        } catch (error) { rejected = true; assert.equal(error, reason); }
        assert.equal(rejected, true, `caught=${caught}, deadline=${deadline}, reason=${String(reason)}`);
      }
    }
  }
});

test('a receiver failure releases its unfinished streaming result before rollback', async () => {
  const receiverFailure = new Error('receiver refused the result');
  const rejectResult = () => { throw receiverFailure; };
  const settled: boolean[] = [];
  const accounting = { started() {}, chargeTransfer() {}, settled(value: boolean) { settled.push(value); } };
  for (const beforeFirstChunk of [true, false]) {
    let delivered = 0;
    await assert.rejects(withComputeDatabase(limits, session => session.command(
      'SELECT i FROM range(5000) t(i)', [], chunk => {
        delivered += chunk.rowCount;
        rejectResult();
      }, undefined, undefined, beforeFirstChunk ? rejectResult : undefined,
    ), undefined, accounting), error => error === receiverFailure);
    if (beforeFirstChunk) assert.equal(delivered, 0);
    else assert(delivered > 0 && delivered < 5000);
  }
  assert.deepEqual(settled, [true, true]);
});

test('refusing or cancelling the first row of a DuckDB output file returns the original reader', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-duckdb-output-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(await realpath(directory), 'output.parquet');
  const output = (await withComputeDatabase(limits, session => session.copyParquet(
    "SELECT * FROM (VALUES (1, '雪'), (2, NULL), (3, '雪')) t(position, label)", [], path,
  ), undefined, undefined, [path])).value;
  const query = 'SELECT label FROM read_parquet(?) ORDER BY position';
  const parameter = [{type: {id: 'VARCHAR'}, value: path}];
  assert.deepEqual((await withComputeDatabase(limits, session => rows(session, query, parameter),
    undefined, undefined, [path])).value, [['雪'], [null], ['雪']]);

  for (const mode of ['refusal', 'cancellation'] as const) {
    await t.test(mode, async t => {
      const controller = new AbortController();
      const refusal = new Error('Original file row was refused');
      const events: string[] = [];
      const stream = DuckDBPreparedStatement.prototype.stream;
      const run = DuckDBConnection.prototype.run;
      const delivered: PhysicalScalar[] = [];
      t.mock.method(DuckDBPreparedStatement.prototype, 'stream', async function (this: DuckDBPreparedStatement) {
        const reader = await stream.call(this);
        const fetch = reader.fetchChunk;
        const close = reader.closeSync;
        t.mock.method(reader, 'fetchChunk', () => { events.push('fetch'); return fetch.call(reader); });
        t.mock.method(reader, 'closeSync', () => { close.call(reader); events.push('return'); });
        return reader;
      });
      t.mock.method(DuckDBConnection.prototype, 'run', function (this: DuckDBConnection,
        ...args: Parameters<DuckDBConnection['run']>) {
        if (args[0] === 'ROLLBACK') events.push('rollback');
        return Reflect.apply(run, this, args);
      });
      await assert.rejects(withComputeDatabase({...limits, maxChunkRows: 1}, session =>
        session.command(query, parameter, frame => {
          delivered.push(...frame.columns[0]);
          if (mode === 'refusal') throw refusal;
          controller.abort();
        }), controller.signal, {
        started() {}, chargeTransfer() {},
        settled(confirmed) { assert.equal(confirmed, true); events.push('settled'); },
      }, [path]), mode === 'refusal' ? cause => cause === refusal : {code: 'Cancelled'});
      assert.deepEqual(delivered, ['雪']);
      assert.deepEqual(events, ['fetch', 'return', 'rollback', 'settled']);
      const original = await stat(path);
      assert.deepEqual({device: original.dev, inode: original.ino, bytes: original.size}, output);
    });
  }
});

test('cooperative Compute does not open a database when its start is refused', async t => {
  const open = t.mock.method(DuckDBInstance, 'create');
  let starts = 0;
  const bound = bindCooperativeDuckDBCompute(limits);
  const observation = await bound(BigInt(limits.memoryBytes), 128, 4096, () => true,
    async () => assert.fail('Compute commands were delivered after the start was refused'), () => true, () => {
      starts++;
      return false;
    });
  assert.equal(starts, 1);
  assert.equal(open.mock.callCount(), 0);
  assert.equal(observation.completed, false);
  assert.equal(observation.stopped, true);
  assert.equal(observation.release(), true);
});

test('cooperative Compute retains the receiver and rollback failures through physical close', async t => {
  const run = DuckDBConnection.prototype.run;
  let rollbacks = 0;
  t.mock.method(DuckDBConnection.prototype, 'run', function (this: DuckDBConnection,
    ...args: Parameters<DuckDBConnection['run']>) {
    if (args[0] === 'ROLLBACK') {
      rollbacks++;
      return Promise.reject(new Error('rollback failed'));
    }
    return Reflect.apply(run, this, args);
  });
  const bound = bindCooperativeDuckDBCompute(limits);
  const observation = await bound(BigInt(limits.memoryBytes), 128, 4096, () => true, async begin => {
    assert.equal(await begin(), true);
    throw new Error('receiver refused the result');
  }, () => true, () => true);
  assert.equal(observation.completed, false);
  assert.equal(observation.stopped, true);
  assert.equal(observation.primary, 'receiver refused the result');
  assert.equal(observation.rollback, 'rollback failed');
  assert.match(observation.cleanup ?? '', /rollback failed/);
  assert.equal(observation.release(), true);
  assert.equal(rollbacks, 1);
});

test('cooperative cancellation rolls back once and retries only the original database close', async t => {
  const controller = new AbortController();
  const run = t.mock.method(DuckDBConnection.prototype, 'run');
  const close = DuckDBInstance.prototype.closeSync;
  const returned: DuckDBInstance[] = [];
  t.mock.method(DuckDBInstance.prototype, 'closeSync', function (this: DuckDBInstance) {
    returned.push(this);
    if (returned.length === 1) throw new Error('close pending');
    return close.call(this);
  });
  let starts = 0;
  const compute = bindCooperativeDuckDBCompute(limits, controller.signal);
  const observation = await compute(BigInt(limits.memoryBytes), 128, 4096, () => true,
    async begin => {
      assert.equal(await begin(), true);
      controller.abort();
      return true;
    }, () => true, () => { starts++; return true; });
  assert.equal(observation.completed, false);
  assert.equal(observation.stopped, false);
  assert.match(observation.cleanup ?? '', /close pending/u);
  assert.equal(observation.release(), false);
  assert.equal(observation.release(), false);
  await new Promise<void>(resolve => setImmediate(resolve));
  assert.equal(observation.release(), true);
  assert.equal(observation.release(), true);
  assert.equal(starts, 1);
  assert.equal(returned.length, 2);
  assert.equal(returned[0], returned[1]);
  assert.deepEqual(run.mock.calls.map(call => call.arguments[0]), ['BEGIN TRANSACTION', 'ROLLBACK']);
});

test('reused INSERT keeps exact payloads and transfer charges without repeated preparation', async () => {
  const execute = (reuse: boolean, configuration: SourceLimits = limits) => withComputeDatabase(configuration, async session => {
    await session.command('CREATE TEMP TABLE imported(i BIGINT, s VARCHAR, d DECIMAL(38,2))', [], discard);
    const insert = reuse ? session.insert : session.command;
    for (const value of ['9223372036854775807', null, '-9223372036854775808']) {
      await insert('INSERT INTO imported VALUES (?, ?, ?)', [
        {type: {id: 'BIGINT'}, value},
        {type: {id: 'VARCHAR'}, value: value === null ? null : '日本語'},
        {type: {id: 'DECIMAL', precision: 38, scale: 2}, value: '99999999999999999999999999999999999999'},
      ], discard);
    }
    return rows(session, 'SELECT * FROM imported');
  });
  const ordinary = await execute(false);
  const reused = await execute(true);
  assert.deepEqual(reused.value, ordinary.value);
  assert.deepEqual(reused.value.map(row => row[0]), ['9223372036854775807', null, '-9223372036854775808']);
  for (const field of ['rows', 'cells', 'transportBytes', 'statements', 'chunks'] as const) {
    assert.equal(reused.usage[field], ordinary.usage[field], field);
  }
  assert.equal(ordinary.usage.preparations, 5);
  assert.equal(reused.usage.preparations, 3);
  assert(reused.usage.prepareMilliseconds <= reused.usage.commandMilliseconds);
  assert(reused.usage.receiveCallbackMilliseconds <= reused.usage.commandMilliseconds);
  assert(reused.usage.cleanupMilliseconds >= 0);
  await assert.rejects(execute(true, {...limits, maxTransportBytes: ordinary.usage.transportBytes - 1}),
    hasCode('TransportBytes'));
});

test('reused INSERT cannot swallow invalid types or continue after cancellation', async () => {
  const abort = new AbortController();
  let writes = 0;
  await assert.rejects(withComputeDatabase(limits, async session => {
    await session.command('CREATE TEMP TABLE imported(i BIGINT)', [], discard);
    await session.insert('INSERT INTO imported VALUES (?)', [{type: {id: 'BIGINT'}, value: '1'}], discard);
    writes++;
    abort.abort();
    await session.insert('INSERT INTO imported VALUES (?)', [{type: {id: 'BIGINT'}, value: '2'}], discard);
    writes++;
  }, abort.signal), hasCode('Cancelled'));
  assert.equal(writes, 1);
  await assert.rejects(withComputeDatabase(limits, async session => {
    await session.command('CREATE TEMP TABLE imported(i BIGINT)', [], discard);
    await session.insert('INSERT INTO imported VALUES (?)', [{type: {id: 'BIGINT'}, value: '1'}], discard);
    try {
      await session.insert('INSERT INTO imported VALUES (?)', [{type: {id: 'BIGINT'}, value: '9223372036854775808'}], discard);
    } catch { /* swallowed by orchestration must still fail the attempt */ }
  }));
  await assert.rejects(withComputeDatabase(limits,
    session => session.insert('SELECT 1', [], discard)), hasCode('StatementKind'));
});

test('cached INSERT destruction failure retains native cleanup ownership until explicit retry', async t => {
  const destroy = DuckDBPreparedStatement.prototype.destroySync;
  let rejectDestroy = false;
  t.mock.method(DuckDBPreparedStatement.prototype, 'destroySync', function (this: DuckDBPreparedStatement) {
    if (rejectDestroy) throw Error('injected prepared destruction failure');
    return destroy.call(this);
  });
  const settled: boolean[] = [];
  let failure!: SessionFailure;
  try {
    await withComputeDatabase(limits, async session => {
      await session.command('CREATE TEMP TABLE imported(i BIGINT)', [], discard);
      await session.insert('INSERT INTO imported VALUES (?)', [{type: {id: 'BIGINT'}, value: '1'}], discard);
      rejectDestroy = true;
    }, undefined, {started() {}, chargeTransfer() {}, settled(value) { settled.push(value); }});
  } catch (error) { failure = error as SessionFailure; }
  rejectDestroy = false;
  assert.equal(failure?.cleanupHandle?.status().pending, true);
  assert.deepEqual(settled, [false]);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.deepEqual(settled, [false, true]);
});

test('single-table filtering and projection preserve duplicate relative order across chunks', async () => {
  const root = fileURLToPath(new URL('../../../../../_build/duckdb-fixtures/', import.meta.url));
  await mkdir(root, { recursive: true });
  const dir = await mkdtemp(join(root, 'order-'));
  const path = join(dir, 'input.duckdb');
  const pattern: [number, number | null][] = [[3, 0], [1, null], [2, 7], [3, 0]];
  const expected = Array.from({ length: 5000 }, (_, i) => pattern[i % 4]);
  try {
    const db = await DuckDBInstance.create(path);
    const connection = await db.connect();
    try {
      await connection.run('CREATE TABLE records(id INTEGER, amount INTEGER)');
      await connection.run(`INSERT INTO records VALUES ${expected.map(([id, amount]) => `(${id},${amount ?? 'NULL'})`).join(',')}`);
    } finally { connection.closeSync(); db.closeSync(); }
    const result = await withAdmittedSourceDatabase(path, limits, async session => {
      let scanChunks = 0;
      let nativeChunks = 0;
      const scan: PhysicalScalar[][] = [];
      const selected: PhysicalScalar[] = [];
      await session.command('SELECT id, amount FROM records', [], chunk => {
        scanChunks++;
        for (let r = 0; r < chunk.rowCount; r++) scan.push(chunk.columns.map(column => column[r]));
      });
      await session.command('SELECT id FROM records WHERE CAST(id AS DOUBLE) > 1', [], chunk => {
        nativeChunks++; selected.push(...chunk.columns[0]);
      });
      assert(scanChunks > 1); assert(nativeChunks > 1);
      return { scan, selected };
    });
    assert.deepEqual(result.value.scan, expected.map(row => row.map(value => value === null ? null : String(value))));
    assert.deepEqual(result.value.selected, expected.filter(([id]) => id > 1).map(([id]) => String(id)));
    assert.equal(result.usage.rows, 8750); // Both actual receipts, not just selected rows.
  } finally { await rm(dir, { recursive: true, force: true }); }
});

for (const bounded of [false, true]) {
test(`exact physical scalar transport and prepared import preserve payloads (${bounded ? 'bounded' : 'whole-input'})`, async () => {
  const configuration = bounded ? {...limits, maxChunkRows: 128, maxChunkBytes: 4096} : limits;
  const output = await withComputeDatabase(configuration, async session => {
    const chunks: SourceChunk[] = [];
    await session.command(`SELECT TRUE AS b, '日本語' AS s,
      9223372036854775807::BIGINT AS i, 18446744073709551615::UBIGINT AS u,
      999999999999999999999999999999999999.99::DECIMAL(38,2) AS d,
      DATE '0001-01-01' AS day,
      TIMESTAMPTZ '2026-09-13 12:34:56.123456+00' AS instant,
      TIMESTAMP '2026-09-13 12:34:56.123456' AS naive,
      -0.0::DOUBLE AS z, NULL::VARCHAR AS n`, [], chunk => chunks.push(chunk));
    assert.equal(chunks.length, 1);
    const chunk = chunks[0];
    assert(Object.isFrozen(chunk.columns[0]));
    assert.deepEqual(chunk.columns.slice(0, 5), [
      [true], ['日本語'], ['9223372036854775807'], ['18446744073709551615'],
      ['99999999999999999999999999999999999999'],
    ]);
    assert.equal(chunk.fields[6].type.id, 'TIMESTAMP_TZ');
    assert.equal(chunk.fields[7].type.id, 'TIMESTAMP');
    assert.equal(chunk.columns[6][0], '1789302896123456');
    assert.equal(chunk.columns[7][0], '1789302896123456');
    // No rounding/admission here: the microsecond remainder survives to MoonBit.
    const parameters = chunk.fields.map((field, i) => ({ type: field.type, value: chunk.columns[i][0] }));
    // A bare bound NULL has no result type. Keep the projected value VARCHAR.
    return rows(session, 'SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?::VARCHAR', parameters);
  });
  assert.equal(output.value[0][4], '99999999999999999999999999999999999999');
  assert.equal(output.value[0][6], '1789302896123456');
  assert.equal(output.value[0][9], null);
  assert.equal(output.usage.statements, 2);
});
}

test('chunk transfer has cumulative bounds and immutable column payloads', async () => {
  const output = await withComputeDatabase(limits, async session => {
    const sizes: number[] = [];
    await session.command('SELECT i::BIGINT AS i FROM range(5000) t(i)', [], chunk => {
      sizes.push(chunk.rowCount);
      assert.throws(() => { (chunk.columns[0] as PhysicalScalar[])[0] = 'broken'; }, TypeError);
    });
    assert(sizes.length > 1);
    return sizes.reduce((a, b) => a + b, 0);
  });
  assert.equal(output.value, 5000);
  assert.equal(output.usage.rows, 5000);
  await assert.rejects(withComputeDatabase({ ...limits, maxRows: 4999 },
    session => session.command('SELECT i::BIGINT FROM range(5000) t(i)', [], discard)), hasCode('Rows'));
  await assert.rejects(withComputeDatabase({ ...limits, maxRows: 1 }, async session => {
    await rows(session, 'SELECT 1');
    await rows(session, 'SELECT 2');
  }), hasCode('Rows'));
  await assert.rejects(withComputeDatabase({ ...limits, maxCells: 1 },
    session => rows(session, 'SELECT 1, 2')), hasCode('Cells'));
  await assert.rejects(withComputeDatabase({ ...limits, maxTransportBytes: 0 },
    session => rows(session, 'SELECT 1 WHERE FALSE')), hasCode('TransportBytes'));
});

test('the admitted Source file is read-only and isolated from Compute', async () => {
  const root = fileURLToPath(new URL('../../../../../_build/duckdb-fixtures/', import.meta.url));
  await mkdir(root, { recursive: true });
  const dir = await mkdtemp(join(root, 'source-'));
  const path = join(dir, 'input.duckdb');
  let db: DuckDBInstance | undefined;
  let conn: DuckDBConnection | undefined;
  try {
    db = await DuckDBInstance.create(path);
    conn = await db.connect();
    await conn.run('CREATE TABLE input(id BIGINT, amount DECIMAL(18,2))');
    await conn.run('INSERT INTO input VALUES (3, 1.25), (1, NULL), (3, 2.50)');
    conn.closeSync(); conn = undefined;
    db.closeSync(); db = undefined;
    const read = await withAdmittedSourceDatabase(path, limits, session => rows(session, 'SELECT id FROM input WHERE id > 1'));
    assert.deepEqual(read.value, [['3'], ['3']]);
    await assert.rejects(withAdmittedSourceDatabase(path, limits,
      session => session.command('DELETE FROM input', [], discard)),
    error => (error as SessionFailure).code === 'StatementKind' || /read.only/i.test((error as Error).message));
    await assert.rejects(withComputeDatabase(limits,
      session => rows(session, 'SELECT * FROM input')), /does not exist/i);
    const after = await withAdmittedSourceDatabase(path, limits, session => rows(session, 'SELECT id FROM input'));
    assert.deepEqual(after.value, [['3'], ['1'], ['3']]);
  } finally {
    conn?.closeSync(); db?.closeSync();
    // Only this test's uniquely created directory, never a user's source.
    await rm(dir, { recursive: true, force: true });
  }
});

test('cancelled, failed and unawaited commands cannot become successful sessions', async () => {
  const abort = new AbortController();
  abort.abort();
  let entered = false;
  await assert.rejects(withComputeDatabase(limits, () => { entered = true; }, abort.signal), hasCode('Cancelled'));
  assert.equal(entered, false);
  const mid = new AbortController();
  let captured!: SourceSession;
  await assert.rejects(withComputeDatabase(limits, async session => {
    captured = session;
    await session.command('SELECT i FROM range(5000) t(i)', [], () => mid.abort());
    return 'must not publish';
  }, mid.signal), hasCode('Cancelled'));
  await assert.rejects(captured.command('SELECT 1', [], discard), hasCode('Cancelled'));
  await assert.rejects(withComputeDatabase(limits, async session => {
    try { await rows(session, 'SELECT * FROM missing'); } catch { /* cannot swallow failure */ }
    return 'must not publish';
  }), /does not exist/i);
  await assert.rejects(withComputeDatabase(limits, session => {
    session.command('SELECT count(*) FROM range(1000000000)', [], discard);
    return 'must not publish';
  }), hasCode('UnawaitedCommand'));
  const next = await withComputeDatabase(limits, session => rows(session, 'SELECT 42'));
  assert.deepEqual(next.value, [['42']]);
});

test('no external file access, parameter narrowing, or statement batches', async () => {
  await assert.rejects(withComputeDatabase(limits,
    session => rows(session, 'COMMIT')), hasCode('StatementKind'));
  await assert.rejects(withComputeDatabase(limits,
    session => rows(session, "SELECT * FROM read_csv('/etc/passwd')")), /disabled|permission/i);
  await assert.rejects(withComputeDatabase(limits,
    session => rows(session, 'SELECT 1; SELECT 2')), hasCode('StatementCount'));
  await assert.rejects(withComputeDatabase(limits,
    session => rows(session, 'SELECT ?', [{ type: { id: 'BIGINT' }, value: '9223372036854775808' }])), hasCode('InvalidPhysicalValue'));
  await assert.rejects(withComputeDatabase(limits,
    session => rows(session, 'SELECT ?', [{ type: { id: 'DECIMAL', precision: 3, scale: 2 }, value: '1000' }])), hasCode('InvalidPhysicalValue'));
});

test('wire byte accounting is exact for declared transport frames', async () => {
  const expectedBytes = Buffer.byteLength('{"parameters":[]}\n' +
    '{"fields":[{"name":"n","type":{"id":"INTEGER"}}]}\n' +
    '{"rowCount":1,"columns":[["42"]]}\n');
  const result = await withComputeDatabase({ ...limits, maxTransportBytes: expectedBytes },
    session => rows(session, 'SELECT 42::INTEGER AS n'));
  assert.equal(result.usage.transportBytes, expectedBytes);
  await assert.rejects(withComputeDatabase({ ...limits, maxTransportBytes: expectedBytes - 1 },
    session => rows(session, 'SELECT 42::INTEGER AS n')), hasCode('TransportBytes'));
});

test('trusted physical accounting charges before acceptance and acknowledges real cleanup', async () => {
  let charged = 0;
  let started = 0;
  const settled: boolean[] = [];
  const accounting = Object.freeze<NonNullable<SourceAccounting>>({
    started() { started++; },
    chargeTransfer(bytes) { charged += bytes; },
    settled(confirmed) { settled.push(confirmed); },
  });
  const result = await withComputeDatabase(limits, session => rows(session, 'SELECT 42'), undefined, accounting);
  assert.equal(charged, result.usage.transportBytes);
  assert.equal(started, 1);
  assert.deepEqual(settled, [true]);
  const spent = charged;
  let accepted = false;
  await assert.rejects(withComputeDatabase(limits,
    session => session.command('SELECT 42', [], () => { accepted = true; }), undefined, {
      started: accounting.started,
      chargeTransfer(bytes) {
        if (charged - spent + bytes > 20) throw new Error('HostTransferLimit');
        accounting.chargeTransfer(bytes);
      },
      settled: accounting.settled,
    }), /HostTransferLimit/);
  assert.equal(accepted, false);
  assert(charged > spent); // the already sent parameter frame is not refunded
  assert.deepEqual(settled, [true, true]);
});

test('cleanup failure retains primary failure and same owned resources until retry settles', async t => {
  const close = DuckDBInstance.prototype.closeSync;
  const primary = Object.freeze(new DuckDBTransportError('PrimaryExecutionFailure'));
  const cleanup = new Error('injected instance close failure');
  let failOnce = true;
  t.mock.method(DuckDBInstance.prototype, 'closeSync', function (this: DuckDBInstance) {
    if (failOnce) { failOnce = false; throw cleanup; }
    return close.call(this);
  });
  const settled: boolean[] = [];
  let failure!: SessionFailure;
  try {
    await withComputeDatabase(limits, async session => {
      await rows(session, 'SELECT 42');
      throw primary;
    }, undefined, { started() {}, chargeTransfer() {}, settled(value) { settled.push(value); } });
  } catch (error) { failure = error as SessionFailure; }
  assert.notEqual(failure, primary);
  assert.equal(failure.code, 'PrimaryExecutionFailure');
  assert.equal(failure.cause, primary);
  assert.equal(failure.primaryFailure, primary);
  assert.deepEqual(failure.cleanupErrors, [cleanup]);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(settled, [false]);
  try {
    const status = await failure.cleanupHandle.retry();
    assert.equal(status.pending, false);
    assert.deepEqual(status.errors, [cleanup]);
    assert.deepEqual(settled, [false, true]);
    assert.equal(failure.primaryFailure, primary);
  } finally {
    if (failure.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
  }
});

test('abort waits for an active native command to settle before returning failure', async () => {
  const abort = new AbortController();
  let delivered = 0;
  await assert.rejects(withComputeDatabase(limits, async session => {
    const command = session.command(
      'SELECT sum(sin(i::DOUBLE)) FROM range(1000000000) t(i)', [],
      () => { delivered++; },
    );
    const timer = setTimeout(() => abort.abort(), 20);
    try { await command; }
    finally { clearTimeout(timer); }
  }, abort.signal), hasCode('Cancelled'));
  assert.equal(delivered, 0);
  // A fresh attempt cannot inherit interruption or an in-flight connection.
  assert.deepEqual((await withComputeDatabase(limits, session => rows(session, 'SELECT 42'))).value, [['42']]);
});

test('cancellation deadline returns the same pending cleanup responsibility without releasing capacity', async () => {
  const abort = new AbortController();
  let ready!: () => void;
  let release!: () => void;
  const entered = new Promise<void>(resolve => { ready = resolve; });
  const held = new Promise<void>(resolve => { release = resolve; });
  const settlements: boolean[] = [];
  let bodyCalls = 0;
  const operation = withComputeDatabase({ ...limits, cancelWaitMs: 0 }, async session => {
    bodyCalls++;
    await session.command('CREATE TABLE pending_input AS SELECT 1 AS id', [], discard);
    ready();
    await held;
    return 'not successful after cancellation';
  }, abort.signal, {
    started() {}, chargeTransfer() {}, settled(value) { settlements.push(value); },
  });
  await entered;
  abort.abort();
  let failure!: SessionFailure;
  try { await operation; assert.fail('cancelled session must reject'); }
  catch (error) { failure = error as SessionFailure; }
  try {
    assert.equal(failure.code, 'Cancelled');
    assert.equal(failure.cleanupPending, true);
    assert.equal(failure.cleanupHandle.status().pending, true);
    assert.deepEqual(settlements, [false]);
  } finally { release(); }
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.deepEqual(settlements, [false, true]);
  assert.equal(bodyCalls, 1);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.deepEqual(settlements, [false, true]);
});

test('invalid cancellation deadlines fail before native resource creation', async () => {
  for (const cancelWaitMs of [-1, 0.5, 2147483648]) {
    let started = false;
    await assert.rejects(withComputeDatabase({ ...limits, cancelWaitMs }, () => {
      assert.fail('invalid limits must not enter body');
    }, new AbortController().signal, {
      started() { started = true; }, chargeTransfer() {}, settled() {},
    }), hasCode('InvalidLimits'));
    assert.equal(started, false);
  }
});

test('native memory exhaustion cannot publish or retain temporary Compute state', async () => {
  let succeeded = false;
  await assert.rejects(withComputeDatabase({ ...limits, memoryBytes: 1024 * 1024 }, async session => {
    await session.command('CREATE TABLE owned_input AS SELECT 1 AS id', [], discard);
    // Consecutive integers can compress inside a table; use a native hash
    // working set to exercise the configured memory ceiling instead.
    await session.command('SELECT i, count(*) FROM range(100000) t(i) GROUP BY i', [], discard);
    succeeded = true;
    return 'must not publish';
  }), /out of memory|failed to allocate|could not allocate/i);
  assert.equal(succeeded, false);
  await assert.rejects(withComputeDatabase(limits, session => rows(session, 'SELECT * FROM owned_input')),
    /does not exist/i);
  assert.deepEqual((await withComputeDatabase(limits, session => rows(session, 'SELECT 42'))).value, [['42']]);
});

test('another process holding the source lock fails without capture and releases cleanly', async () => {
  const root = fileURLToPath(new URL('../../../../../_build/duckdb-fixtures/', import.meta.url));
  await mkdir(root, { recursive: true });
  const dir = await mkdtemp(join(root, 'lock-'));
  const path = join(dir, 'input.duckdb');
  let child: ChildProcess | undefined;
  let exited: Promise<{code: number | null; signal: NodeJS.Signals | null}> | undefined;
  try {
    const instance = await DuckDBInstance.create(path);
    const connection = await instance.connect();
    try { await connection.run('CREATE TABLE input AS SELECT 7 AS id'); }
    finally { connection.closeSync(); instance.closeSync(); }
    child = fork(fileURLToPath(new URL('./fixtures/hold-writer.mjs', import.meta.url)), [path], {
      stdio: ['ignore', 'ignore', 'pipe', 'ipc'],
    });
    let stderr = '';
    child.stderr!.on('data', data => { stderr += data; });
    exited = new Promise(resolve => child!.once('exit', (code, signal) => resolve({ code, signal })));
    await new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('lock fixture startup timed out')), 10000);
      child!.once('message', message => {
        clearTimeout(timer);
        if ((message as {ready?: unknown}).ready === true) resolve();
        else reject(new Error('invalid lock fixture message'));
      });
      child!.once('error', error => { clearTimeout(timer); reject(error); });
      exited!.then(() => { clearTimeout(timer); reject(new Error(`lock fixture exited: ${stderr}`)); });
    });
    let entered = false;
    await assert.rejects(withAdmittedSourceDatabase(path, limits, () => { entered = true; }), /lock/i);
    assert.equal(entered, false);
    child.send('release');
    assert.deepEqual(await exited, { code: 0, signal: null });
    child = undefined;
    assert.deepEqual((await withAdmittedSourceDatabase(path, limits, session => rows(session, 'SELECT id FROM input'))).value, [['7']]);
  } finally {
    if (child) { child.kill(); await exited; }
    await rm(dir, { recursive: true, force: true });
  }
});


test('optional native metadata receiver observes an empty cursor after its actual charge', async () => {
  const events: string[] = [];
  let charged = 0;
  const result = await withComputeDatabase(limits, async session => {
    await session.command('SELECT 1::INTEGER AS id LIMIT 0', [], () => assert.fail('No row batch'),
      false, 'ordinary', fields => {
        assert(charged > 0);
        assert.deepEqual(fields, [{name: 'id', type: {id: 'INTEGER'}}]);
        events.push('metadata');
      });
  }, undefined, {started() {events.push('started');}, chargeTransfer(bytes) {charged += bytes;},
    settled(confirmed) {events.push(confirmed ? 'stopped' : 'pending');}});
  assert.equal(charged, result.usage.transportBytes);
  assert.deepEqual(events, ['started', 'metadata', 'stopped']);
  await assert.rejects(withComputeDatabase(limits, session => session.command(
    'SELECT 1::INTEGER AS id LIMIT 0', [], discard, false, 'ordinary', () => {throw new Error('MetadataRefused');})),
  /MetadataRefused/);
});
