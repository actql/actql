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
  assert.equal(settlement.completed, true);
  assert.equal(settlement.closed(), true);
});

test('cooperative Whole Source returns the original page refusal and settles without another command', async t => {
  const path = await wholeSourceDatabase(t);
  const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
  const refusal = new Error('original page refused');
  const pages: number[] = [];
  const failures: unknown[] = [];
  let starts = 0, charges = 0, commands = 0;
  const read = bindCooperativeDuckDBRead(limits, undefined, {
    path, grant, started() {starts++;}, failed(error) {failures.push(error);},
  });
  const settlement = await read(path, BigInt(limits.memoryBytes), limits.maxChunkRows, limits.maxChunkBytes,
    async command => {
      commands++;
      await command({sql: 'SELECT payload FROM entries ORDER BY payload', parameters: []}, () => {
        pages.push(0);
        return true;
      }, count => {
        pages.push(count);
        throw refusal;
      });
      assert.fail('the second command must not start after the refusal');
    }, () => true, () => true, () => {charges++; return true;});
  assert.equal(starts, 1);
  assert.equal(commands, 1);
  assert.equal(charges, 3);
  assert.deepEqual(pages, [0, 1]);
  assert.equal(failures.length, 1);
  assert.strictEqual(failures[0], refusal);
  assert.equal(settlement.completed, false);
  assert.equal(settlement.closed(), true);
});
