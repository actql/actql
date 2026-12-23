import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {canonical, typedCatalog} from './typed-catalog.mjs';

type Contract = Parameters<typeof typedCatalog>[1];
type ScalarCase = readonly [
  name: string, sqlType: string, contract: Contract, sql: string, invalid?: string,
];

// Author the physical database inputs independently of the selected rows.
const scalarCases: readonly ScalarCase[] = [
  ['text', 'VARCHAR', {type: 'string'}, "'日本語'"],
  ['text-decomposed', 'VARCHAR', {type: 'string'}, "concat('e', chr(769))"],
  ['text-crlf', 'VARCHAR', {type: 'string'}, 'concat(chr(13), chr(10))'],
  ['boolean', 'BOOLEAN', {type: 'boolean'}, 'TRUE'],
  ['integer', 'BIGINT', {type: 'number'}, '9007199254740992', '9007199254740993'],
  ['number', 'DOUBLE', {type: 'number'}, '-1.5', "'Infinity'::DOUBLE"],
  ['decimal', 'DECIMAL(38,2)', {type: 'decimal', precision: 38, scale: 2},
    "'999999999999999999999999999999999999.99'::DECIMAL(38,2)"],
  ['date', 'DATE', {type: 'date'}, "DATE '2000-02-29'", "DATE 'infinity'"],
  ['timestamp', 'TIMESTAMPTZ', {type: 'timestamp'}, "TIMESTAMPTZ '1969-12-31 23:59:59.999+00'",
    "TIMESTAMPTZ '1969-12-31 23:59:59.999001+00'"],
];

export const scalarSelectedRows = [{id: 3}, {id: 3}];

export async function issuedScalarConfiguration(root: string): Promise<string[]> {
  const catalogs = await readFile(join(root, 'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
  const catalog = catalogs.slice(catalogs.indexOf('fn query_amount_nullable_catalog'))
    .match(/query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")\s*,\s*expected="([^"]+)"/);
  assert(catalog);
  const contracts = await pinnedEngineContracts(root);
  return [JSON.parse(catalog[1]) as string, catalog[2], ...contracts,
    await readFile(join(root, 'spec/contracts/actql-query-acquisition.json'), 'utf8'),
    await readFile(join(root, 'spec/contracts/actql-query-process-evidence.json'), 'utf8')];
}

export async function* issuedScalarFixtures(directory: string, configuration: readonly string[]) {
  const seed: Parameters<typeof typedCatalog>[0] = JSON.parse(configuration[0]);
  for (const [name, sqlType, contract, sql, invalid] of scalarCases) {
    const catalog = typedCatalog(seed, {...contract, nullable: true});
    const inputs = [canonical(catalog), catalog.evidence_bundle_cid, ...configuration.slice(2)];
    for (const excluded of invalid === undefined ? ['NULL'] : ['NULL', invalid]) {
      const variant = excluded === 'NULL' ? name : `${name}-invalid-excluded`;
      const path = join(directory, `${variant}.duckdb`);
      const database = await DuckDBInstance.create(path);
      const connection = await database.connect();
      try {
        await connection.run(`CREATE TABLE records(id DOUBLE, amount ${sqlType})`);
        await connection.run(`INSERT INTO records VALUES (3,${sql}),(1,${excluded}),(3,${sql})`);
      } finally { connection.closeSync(); database.closeSync(); }
      yield {name: variant, path, inputs};
    }
  }
}
