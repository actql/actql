import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {DuckDBConnection, DuckDBInstance} from '@duckdb/node-api';
import {bindCooperativeDuckDBRead} from '../cooperative-source.mjs';
import {authorizeLocalDatabase} from '../session.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

const limits = {maxRows: 20, maxCells: 20, maxTransportBytes: 10000, maxSqlBytes: 5000,
  maxParameters: 1, maxColumns: 1, maxChunkRows: 1, maxChunkBytes: 500,
  memoryBytes: 128 * 1024 * 1024, threads: 1};

async function wholeSourceDatabase(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-duckdb-cooperative-whole-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const database = join(directory, 'source.duckdb');
  const instance = await DuckDBInstance.create(database);
  try {
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE entries(payload VARCHAR NOT NULL)');
      await connection.run("INSERT INTO entries VALUES ('é'), ('日本語')");
    } finally {connection.closeSync();}
  } finally {instance.closeSync();}
  return database;
}

test('cooperative Whole Source keeps one read transaction and exact UTF-8 charges across commands', async t => {
  const path = await wholeSourceDatabase(t);
  const charges: bigint[] = [];
  const controls: {connection: DuckDBConnection; sql: string}[] = [];
  const nativeRun = DuckDBConnection.prototype.run;
  t.mock.method(DuckDBConnection.prototype, 'run', function (this: DuckDBConnection, ...args: Parameters<typeof nativeRun>) {
    if (['BEGIN TRANSACTION', 'COMMIT', 'ROLLBACK'].includes(args[0])) {
      controls.push({connection: this, sql: args[0]});
    }
    return nativeRun.apply(this, args);
  });
  let starts = 0;
  const metadata: string[] = [];
  const pages: [number, string][] = [];
  const fields = (wire: string) => {metadata.push(wire); return true;};
  const chunk = (rows: number, wire: string) => {pages.push([rows, wire]); return true;};
  const read = bindCooperativeDuckDBRead(limits);
  const settlement = await read(path, BigInt(limits.memoryBytes), limits.maxChunkRows, limits.maxChunkBytes, async command => {
    assert.equal(await command({sql: 'SELECT payload FROM entries ORDER BY payload', parameters: []}, fields, chunk), true);
    assert.equal(await command({sql: 'SELECT payload FROM entries WHERE false', parameters: []}, fields, chunk), true);
    return true;
  }, () => true, () => {starts++; return true;}, bytes => {charges.push(bytes); return true;});
  const parameter = BigInt(Buffer.byteLength('{"parameters":[]}\n'));
  const header = BigInt(Buffer.byteLength('{"fields":[{"name":"payload","type":{"id":"VARCHAR"}}]}\n'));
  const frames = ['é', '日本語'].map(payload =>
    BigInt(Buffer.byteLength(JSON.stringify({rowCount: 1, columns: [[payload]]}) + '\n')));
  assert.deepEqual(charges, [parameter, header, ...frames, parameter, header]);
  assert.deepEqual(metadata, ['[["payload","VARCHAR",null,null]]', '[["payload","VARCHAR",null,null]]']);
  assert.deepEqual(pages, [[1, '[["é"]]'], [1, '[["日本語"]]']]);
  assert.equal(starts, 1);
  // One read-only transaction ends through the physical close path.
  assert.deepEqual(controls.map(event => event.sql), ['BEGIN TRANSACTION', 'ROLLBACK']);
  assert.strictEqual(controls[0].connection, controls[1].connection);
  assert.equal(settlement.outcome, 'completed');
  assert.equal(settlement.closed(), true);
});

test('cooperative Whole Source returns the original page refusal and settles without another command', async t => {
  const path = await wholeSourceDatabase(t);
  const refusal = new Error('original page refused');
  const pages: number[] = [];
  const failures: unknown[] = [];
  let starts = 0, charges = 0, commands = 0;
  const read = bindCooperativeDuckDBRead(limits);
  const settlement = await read(path, BigInt(limits.memoryBytes), limits.maxChunkRows, limits.maxChunkBytes,
    async command => {
      commands++;
      try {
        await command({sql: 'SELECT payload FROM entries ORDER BY payload', parameters: []}, () => {
          pages.push(0);
          return true;
        }, count => {
          pages.push(count);
          throw refusal;
        });
      } catch (cause) {
        failures.push(cause);
        // Match the shared Host's rejected command observation.
        return false;
      }
      assert.fail('the second command must not start after the refusal');
    }, () => true, () => {starts++; return true;}, () => {charges++; return true;});
  assert.equal(starts, 1);
  assert.equal(commands, 1);
  assert.equal(charges, 3);
  assert.deepEqual(pages, [0, 1]);
  assert.equal(failures.length, 1);
  assert.strictEqual(failures[0], refusal);
  assert(settlement.outcome === 'failed');
  assert.equal(settlement.code, undefined);
  assert.equal(settlement.closed(), true);
});

test('cooperative Whole Source keeps a receiver refusal distinct from a physical failure', async t => {
  const path = await wholeSourceDatabase(t);
  const read = bindCooperativeDuckDBRead(limits);
  const result = await read(path, BigInt(limits.memoryBytes), limits.maxChunkRows, limits.maxChunkBytes,
    command => command({sql: 'SELECT payload FROM entries', parameters: []}, () => false,
      () => assert.fail('a refused header must prevent rows')),
    () => true);
  assert.equal(result.outcome, 'declined');
  assert.equal(result.closed(), true);
});

test('captured Source reports the physical failure and lends exactly one cleanup owner', async t => {
  const path = await wholeSourceDatabase(t);
  const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
  let starts = 0, closes = 0;
  let allowClose = false;
  const physicalClose = DuckDBInstance.prototype.closeSync;
  t.mock.method(DuckDBInstance.prototype, 'closeSync', function (this: DuckDBInstance) {
    closes++;
    if (!allowClose) throw new Error('retained DuckDB close');
    return physicalClose.call(this);
  });
  type Failure = {code?: string; cleanupHandle?: {retry(): Promise<unknown>}};
  const observed: {failure: Failure; refused: boolean}[] = [];
  const read = bindCooperativeDuckDBRead({...limits, maxRows: 1}, undefined, {
    path, grant,
    started() {starts++;},
    failed(failure, refused) {observed.push({failure: failure as Failure, refused});},
  });
  const result = await read(path, BigInt(limits.memoryBytes), limits.maxChunkRows, limits.maxChunkBytes,
    command => command({sql: 'SELECT payload FROM entries ORDER BY payload', parameters: []}, () => true, () => true),
    () => true);
  const cleanup = observed[0]?.failure.cleanupHandle;
  try {
    assert.equal(starts, 1);
    assert.equal(observed.length, 1);
    assert.equal(observed[0].failure.code, 'Rows');
    assert.equal(observed[0].refused, false);
    assert(result.outcome === 'failed');
    assert.equal(result.code, 'Rows');
    assert.equal(result.closed(), false);
    assert.equal(result.closed(), false);
    await new Promise<void>(resolve => setImmediate(resolve));
    assert.equal(closes, 1, 'observing a captured settlement must not schedule a retry');
    assert.ok(cleanup);
  } finally {
    allowClose = true;
    if (cleanup !== undefined) await cleanup.retry();
  }
  assert.equal(result.closed(), true);
  assert.equal(closes, 2);
});
