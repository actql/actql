import test from 'node:test';
import assert from 'node:assert/strict';
import {DuckDBInstance, DOUBLE, BOOLEAN, INTEGER, VARCHAR, type DuckDBAppender, type DuckDBValue} from '@duckdb/node-api';
import {createPhysicalAppender} from '../physical-appender.mjs';
import {exportPhysicalValue, physicalType} from '../physical-values.mjs';

test('physical appender validates the whole row before native writes and poisons partial native failure', () => {
  const writes: (number | string)[] = [];
  const native = {columnCount: 2, columnType: i => i ? VARCHAR : INTEGER,
    appendInteger: value => writes.push(value), appendVarchar: value => writes.push(value),
    endRow: () => writes.push('end')} satisfies Pick<DuckDBAppender,
    'columnCount' | 'columnType' | 'appendInteger' | 'appendVarchar' | 'endRow'> as unknown as DuckDBAppender;
  const row = [{type: {id: 'INTEGER'}, value: '3'}, {type: {id: 'VARCHAR'}, value: 'x'}];
  const adapter = createPhysicalAppender(native, 2);
  assert.throws(() => adapter.append([row[0], {type: {id: 'VARCHAR'}, value: 4}]),
    {code: 'InvalidPhysicalValue'});
  assert.throws(() => adapter.append([row[0], {type: {id: 'INTEGER'}, value: '4'}]),
    {code: 'ImportPhysicalType'});
  assert.deepEqual(writes, []);
  adapter.append(row);
  assert.deepEqual(writes, [3, 'x', 'end']);
  const charges: number[] = [];
  assert.throws(() => adapter.append([row[0], {type: {id: 'VARCHAR'}, value: 4}],
    bytes => charges.push(bytes)), {code: 'InvalidPhysicalValue'});
  assert.deepEqual(charges, [] as number[]);
  assert.deepEqual(writes, [3, 'x', 'end']);
  assert.throws(() => adapter.append(row, () => { throw Error('budget'); }), /budget/);
  assert.deepEqual(writes, [3, 'x', 'end']);
  adapter.append(row, bytes => charges.push(bytes));
  assert.deepEqual(charges, [34]);
  assert.deepEqual(writes, [3, 'x', 'end', 3, 'x', 'end']);
  native.appendVarchar = () => { throw Error('native failure'); };
  assert.throws(() => adapter.append(row), /native failure/);
  assert.throws(() => adapter.append(row), {code: 'AppenderUnavailable'});
  adapter.invalidate();
  assert.throws(() => adapter.append(row), {code: 'AppenderUnavailable'});
});

test('bounded column chunks append complete rows and retain failure ownership', () => {
  const chunks: DuckDBValue[][] = [];
  const native = {columnCount: 1, columnType: () => INTEGER,
    appendDataChunk: chunk => chunks.push(chunk.getColumnValues(0))} satisfies Pick<DuckDBAppender,
    'columnCount' | 'columnType' | 'appendDataChunk'> as unknown as DuckDBAppender;
  const adapter = createPhysicalAppender(native, 1, {rows: 2, bytes: 100});
  for (const value of ['1', '2', '3']) {
    adapter.append([{type: {id: 'INTEGER'}, value}]);
  }
  assert.deepEqual(chunks, [[1, 2]]);
  assert.throws(() => adapter.append([{type: {id: 'INTEGER'}, value: '4.0'}]),
    {code: 'InvalidPhysicalValue'});
  assert.deepEqual(chunks, [[1, 2]]);
  adapter.flush();
  assert.deepEqual(chunks, [[1, 2], [3]]);
  native.appendDataChunk = () => { throw Error('native chunk failure'); };
  adapter.append([{type: {id: 'INTEGER'}, value: '4'}]);
  assert.throws(() => adapter.flush(), /native chunk failure/);
  assert.throws(() => adapter.append([{type: {id: 'INTEGER'}, value: '5'}]),
    {code: 'AppenderUnavailable'});
});

test('scalar batches preserve exact doubles and reject malformed rows before native write', () => {
  const chunks: DuckDBValue[][][] = [];
  const native = {columnCount: 3,
    columnType: index => [DOUBLE, BOOLEAN, VARCHAR][index],
    appendDataChunk: chunk => chunks.push([0, 1, 2].map(index => chunk.getColumnValues(index)))} satisfies Pick<DuckDBAppender,
    'columnCount' | 'columnType' | 'appendDataChunk'> as unknown as DuckDBAppender;
  const appender = createPhysicalAppender(native, 3, {rows: 2, bytes: 1024});
  const charges: number[] = [];
  let staged = 0;
  const append = (rows: readonly unknown[]) => appender.appendScalarRows(rows, ['x', 'y', 'z'],
    () => {}, bytes => { charges.push(bytes); }, () => { staged++; });
  assert.equal(appender.scalarColumnCount, 3);
  assert.throws(() => append([{x: -0, y: 'true', z: 'é'}]),
    {code: 'InvalidScalarImport'});
  assert.throws(() => append([{x: -0, y: 'true', wrong: 'é'}]), {code: 'InvalidScalarImportRow'});
  assert.deepEqual(charges, [] as number[]);
  assert.throws(() => append([{x: -0, y: true, z: 'é'}, {x: 1, y: false, z: 2}]),
    {code: 'InvalidScalarImport'});
  assert.equal(staged, 1);
  assert.equal(chunks.length, 0);
  append([{x: 1e308, y: false, z: null}]);
  appender.flush();
  assert.equal(chunks.length, 1);
  assert.equal(Object.is(chunks[0][0][0], -0), true);
  assert.deepEqual(chunks[0][0].slice(1), [1e308]);
  assert.deepEqual(chunks[0][1], [true, false]);
  assert.deepEqual(chunks[0][2], ['é', null]);
  assert.deepEqual(charges, [44, 43]);
  assert.equal(staged, 2);
});

test('real appender preserves adopted physical scalar extremes, null and duplicate order', async () => {
  const db = await DuckDBInstance.create(':memory:');
  const connection = await db.connect();
  let native;
  const parameters = [
    {type: {id: 'BOOLEAN'}, value: true},
    {type: {id: 'VARCHAR'}, value: '日本語😀'},
    {type: {id: 'BIGINT'}, value: '9223372036854775807'},
    {type: {id: 'UBIGINT'}, value: '18446744073709551615'},
    {type: {id: 'DECIMAL', precision: 38, scale: 2}, value: '99999999999999999999999999999999999999'},
    {type: {id: 'DATE'}, value: '-719162'},
    {type: {id: 'TIMESTAMP_TZ'}, value: '1789302896123456'},
    {type: {id: 'TIMESTAMP_NS'}, value: '1789302896123456789'},
    {type: {id: 'DOUBLE'}, value: '8000000000000000'},
    {type: {id: 'VARCHAR'}, value: null},
    {type: {id: 'TINYINT'}, value: '-128'},
    {type: {id: 'SMALLINT'}, value: '-32768'},
    {type: {id: 'INTEGER'}, value: '-2147483648'},
    {type: {id: 'HUGEINT'}, value: '-170141183460469231731687303715884105728'},
    {type: {id: 'UTINYINT'}, value: '255'},
    {type: {id: 'USMALLINT'}, value: '65535'},
    {type: {id: 'UINTEGER'}, value: '4294967295'},
    {type: {id: 'UHUGEINT'}, value: '340282366920938463463374607431768211455'},
    {type: {id: 'FLOAT'}, value: '80000000'},
    {type: {id: 'TIMESTAMP'}, value: '1789302896123456'},
    {type: {id: 'TIMESTAMP_S'}, value: '1789302896'},
    {type: {id: 'TIMESTAMP_MS'}, value: '1789302896123'},
  ];
  try {
    const columns = parameters.map(({type}, i) => `c${i} ${type.id === 'DECIMAL'
      ? `DECIMAL(${type.precision},${type.scale})` : type.id === 'TIMESTAMP_TZ' ? 'TIMESTAMPTZ' : type.id}`);
    await connection.run(`CREATE TEMP TABLE probe(${columns.join(', ')})`);
    native = await connection.createAppender('probe', 'main', 'temp');
    const appender = createPhysicalAppender(native, parameters.length,
      {rows: 2, bytes: 10000});
    appender.append(parameters);
    appender.append(parameters);
    appender.flush();
    appender.invalidate();
    native.closeSync();
    native = undefined;
    const result = await connection.runAndReadAll('SELECT * FROM probe');
    const fields = Array.from({length: result.columnCount}, (_, i) => physicalType(result.columnType(i)));
    const rows = result.getRows().map(row => row.map((cell, i) => exportPhysicalValue(cell, fields[i])));
    assert.deepEqual(fields, parameters.map(value => value.type));
    assert.deepEqual(rows, [parameters.map(value => value.value), parameters.map(value => value.value)]);
  } finally {
    try { native?.closeSync(); } finally {
      try { connection.closeSync(); } finally { db.closeSync(); }
    }
  }
});
