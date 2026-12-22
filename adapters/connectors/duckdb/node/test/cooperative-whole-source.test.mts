import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {DuckDBInstance} from '@duckdb/node-api';
import {authorizeLocalDatabase, readCooperativeDuckDBWholeSource} from '../cooperative-source.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

const limits = {maxRows: 20, maxCells: 20, maxTransportBytes: 10000, maxSqlBytes: 5000,
  maxParameters: 1, maxColumns: 1, maxChunkRows: 1, maxChunkBytes: 500,
  memoryBytes: 128 * 1024 * 1024, threads: 1};

async function wholeSourceGrant(t: TestContext) {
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
  return authorizeLocalDatabase(database, fixtureSourceAccess);
}

test('cooperative Whole Source keeps one read transaction and exact UTF-8 charges across commands', async t => {
  const grant = await wholeSourceGrant(t);
  const charges: bigint[] = [];
  const settlements: boolean[] = [];
  let starts = 0;
  const {value: pages} = await readCooperativeDuckDBWholeSource(grant, limits, async command => {
    const received: [string, string, number][] = [];
    const page = async (fields: string, columns: string, count: number) => {received.push([fields, columns, count]);};
    const first = await command('SELECT payload FROM entries ORDER BY payload', page);
    const withheld = await command('SELECT payload FROM entries WHERE false', page);
    assert.deepEqual([first.rows, first.cells, withheld.rows, withheld.cells], [2, 2n, 2, 2n]);
    const parameter = BigInt(Buffer.byteLength('{"parameters":[]}\n'));
    const metadata = BigInt(Buffer.byteLength('{"fields":[{"name":"payload","type":{"id":"VARCHAR"}}]}\n'));
    const frames = ['é', '日本語'].map(payload =>
      BigInt(Buffer.byteLength(JSON.stringify({rowCount: 1, columns: [[payload]]}) + '\n')));
    assert.deepEqual(charges, [parameter, metadata, ...frames, parameter, metadata]);
    assert.equal(first.headerBytes, parameter + metadata);
    assert.equal(first.widestRowBytes, frames[1]);
    assert.equal(first.bytes, parameter + metadata + frames[0] + frames[1]);
    assert.equal(withheld.headerBytes, parameter + metadata);
    assert.equal(withheld.widestRowBytes, 0n);
    assert.equal(withheld.bytes, first.bytes + withheld.headerBytes);
    return received;
  }, undefined, {
    started() {starts++;},
    chargeTransfer(bytes) {charges.push(BigInt(bytes));},
    settled(stopped) {settlements.push(stopped);},
  });
  const fields = '[["payload","VARCHAR",null,null]]';
  assert.deepEqual(pages, [[fields, '[[]]', 0], [fields, '[["é"]]', 1],
    [fields, '[["日本語"]]', 1], [fields, '[[]]', 0]]);
  assert.equal(starts, 1);
  assert.deepEqual(settlements, [true]);
});

test('cooperative Whole Source returns the original page refusal and settles without another command', async t => {
  const grant = await wholeSourceGrant(t);
  const refusal = new Error('original page refused');
  const settlements: boolean[] = [];
  const pages: number[] = [];
  let starts = 0, charges = 0;
  await assert.rejects(readCooperativeDuckDBWholeSource(grant, limits, async command => {
    await command('SELECT payload FROM entries ORDER BY payload', async (_fields, _columns, count) => {
      pages.push(count);
      if (count > 0) throw refusal;
    });
    assert.fail('the second command must not start after the refusal');
  }, undefined, {
    started() {starts++;},
    chargeTransfer() {charges++;},
    settled(stopped) {settlements.push(stopped);},
  }), error => error === refusal);
  assert.equal(starts, 1);
  assert.equal(charges, 3);
  assert.deepEqual(pages, [0, 1]);
  assert.deepEqual(settlements, [true]);
});
