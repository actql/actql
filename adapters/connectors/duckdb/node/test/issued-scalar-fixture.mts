import {join} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {canonical, typedCatalog} from './typed-catalog.mjs';

type Contract = Parameters<typeof typedCatalog>[1];
type Scalar = string | number | boolean;
type ScalarCase = readonly [
  name: string, sqlType: string, contract: Contract, sql: string, value: Scalar, invalid?: string,
];

// Author both the database inputs and the expected canonical receipt preimages.
const scalarCases: readonly ScalarCase[] = [
  ['text', 'VARCHAR', {type: 'string'}, "'日本語'", '日本語'],
  ['text-decomposed', 'VARCHAR', {type: 'string'}, "concat('e', chr(769))", 'e\u0301'],
  ['text-crlf', 'VARCHAR', {type: 'string'}, 'concat(chr(13), chr(10))', '\r\n'],
  ['boolean', 'BOOLEAN', {type: 'boolean'}, 'TRUE', true],
  ['integer', 'BIGINT', {type: 'number'}, '9007199254740992', 9007199254740992, '9007199254740993'],
  ['number', 'DOUBLE', {type: 'number'}, '-1.5', -1.5, "'Infinity'::DOUBLE"],
  ['decimal', 'DECIMAL(38,2)', {type: 'decimal', precision: 38, scale: 2},
    "'999999999999999999999999999999999999.99'::DECIMAL(38,2)", '999999999999999999999999999999999999.99'],
  ['date', 'DATE', {type: 'date'}, "DATE '2000-02-29'", '2000-02-29', "DATE 'infinity'"],
  ['timestamp', 'TIMESTAMPTZ', {type: 'timestamp'}, "TIMESTAMPTZ '1969-12-31 23:59:59.999+00'",
    '1969-12-31T23:59:59.999Z', "TIMESTAMPTZ '1969-12-31 23:59:59.999001+00'"],
];

export const scalarSelectedRows = [{id: 3}, {id: 3}];

export async function* issuedScalarFixtures(directory: string, configuration: readonly string[]) {
  const seed: Parameters<typeof typedCatalog>[0] = JSON.parse(configuration[0]);
  for (const [name, sqlType, contract, sql, value, invalid] of scalarCases) {
    const catalog = typedCatalog(seed, {...contract, nullable: true});
    const inputs = [canonical(catalog), catalog.evidence_bundle_cid, ...configuration.slice(2)];
    for (const excluded of invalid === undefined ? ['NULL'] : ['NULL', invalid]) {
      const scan = excluded === 'NULL' ? [{amount: value, id: 3}, {amount: null, id: 1}, {amount: value, id: 3}] : undefined;
      const variant = scan === undefined ? `${name}-invalid-excluded` : name;
      const path = join(directory, `${variant}.duckdb`);
      const database = await DuckDBInstance.create(path);
      const connection = await database.connect();
      try {
        await connection.run(`CREATE TABLE records(id DOUBLE, amount ${sqlType})`);
        await connection.run(`INSERT INTO records VALUES (3,${sql}),(1,${excluded}),(3,${sql})`);
      } finally { connection.closeSync(); database.closeSync(); }
      yield {name: variant, path, inputs, scan};
    }
  }
}
