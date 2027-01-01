import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import type {DuckDBConnection} from '@duckdb/node-api';

const input = [
  {id: 1, name: '10'}, {id: 2, name: '20'}, {id: 3, name: '-5'}, {id: 4, name: '40'},
  {id: 5, name: '15'}, {id: 6, name: '0'}, {id: 7, name: '9'}, {id: 8, name: '12'},
  {id: 9, name: '11'}, {id: 10, name: '30'},
];
const csvInputs = {events: 'id,name\n' + input.map(({id, name}) => id + ',' + name + '\n').join(''), labels: 'id,name\n'};

type PublicValue = number | string | null;
type Case = {
  name: string;
  source: string;
  format: 'sql' | 'aql';
  resultName: 'main' | 'answer';
  program: 'original.sql' | 'original.aql';
  csv: true;
  secondTable: false;
  csvInputs: typeof csvInputs;
  expectedPosts: string[];
  expectedRows: Record<string, PublicValue>[];
  store: boolean;
  expectedStoreBody: string | null;
  attachmentRows: number | null;
};

function publicColumn(value: unknown, integer: 'string' | 'number'): PublicValue {
  if (typeof value === 'bigint') {
    if (integer === 'string') return String(value);
    assert(Number.isSafeInteger(Number(value)));
    return Number(value);
  }
  assert(value === null || typeof value === 'string' || typeof value === 'number');
  return value;
}

export async function installedCaseNormalizationCases(duckdb: DuckDBConnection): Promise<Case[]> {
  await duckdb.run('CREATE SCHEMA local');
  await duckdb.run('CREATE TABLE local.events(id BIGINT, name VARCHAR)');
  await duckdb.run('INSERT INTO local.events VALUES ' +
    input.map(({id, name}) => `(${id}, '${name}')`).join(','));
  const cases: Case[] = [];
  async function add(name: string, query: string, numberedColumns: readonly string[] = [],
    format: 'sql' | 'aql' = 'sql', store = false, authoredStore?: string) {
    const oracle = (await duckdb.runAndReadAll(query)).getRowObjects();
    const expectedRows = oracle.map(row => Object.fromEntries(Object.entries(row).map(([column, value]) =>
      [column, publicColumn(value, numberedColumns.includes(column) ? 'number' : 'string')])));
    const source = format === 'sql' ? query : store
      ? (authoredStore
        ?? query.replace(/ ORDER BY id$/u, '') + "\n|> ASSERT UNIQUE BY (id)\n|> SERIALIZE FORMAT JSONL ORDER BY id") +
        " OPTIONS (name = 'one.jsonl', max_rows = 10, max_bytes = 512)" +
        '\n|> RESULT answer\n|> EFFECT STORE destination.files SET (path = name, content = content)\n'
      : query + '\n|> RESULT answer\n';
    cases.push({name, source, format, resultName: format === 'sql' ? 'main' : 'answer',
      program: format === 'sql' ? 'original.sql' : 'original.aql', csv: true, secondTable: false,
      csvInputs, expectedPosts: [], expectedRows, store,
      expectedStoreBody: store ? oracle.map(row => JSON.stringify({id: publicColumn(row.id, 'string'), x: row.x})).join('\n') + '\n' : null,
      attachmentRows: store ? oracle.length : null});
  }
  for (const form of ['searched', 'simple'] as const) {
    for (const [type, branch] of [['int64', 'id'], ['double', 'CAST(name AS DOUBLE)'], ['string', 'name']] as const) {
      const expression = form === 'searched' ? `CASE WHEN id < 4 THEN ${branch} END` : `CASE id WHEN 1 THEN ${branch} END`;
      const prefix = `case-${form}-${type}`;
      await add(prefix + '-select', `SELECT id, ${expression} AS x FROM local.events ORDER BY id`);
      await add(prefix + '-where', `SELECT id FROM local.events WHERE (${expression}) IS NOT NULL ORDER BY id`);
      await add(prefix + '-count', `SELECT COUNT(${expression}) AS x FROM local.events`, ['x']);
      // SUM remains numeric even when the CASE itself returns text.
      const numeric = type === 'string' ? `CAST((${expression}) AS INT64)` : expression;
      await add(prefix + '-sum', `SELECT SUM(${numeric}) AS x FROM local.events`);
    }
  }
  for (const name of ['select', 'sum'] as const) {
    const source = await readFile(new URL(`./f80-case-${name}.sql`, import.meta.url), 'utf8');
    await add('f80-case-' + name, source);
  }
  await add('case-aql', "SELECT id, CASE WHEN id < 4 THEN name END AS x FROM local.events ORDER BY id", [], 'aql');
  await add('case-aql-store', "SELECT id, CASE WHEN id < 4 THEN name END AS x FROM local.events ORDER BY id", [], 'aql', true);
  await add('case-searched-int64-explicit',
    'SELECT id, CASE WHEN id < 4 THEN id ELSE NULL END AS x FROM local.events ORDER BY id');
  const eight = Array.from({length: 8}, (_, index) =>
    `CASE WHEN id <= ${index + 1} THEN id END AS c${index + 1}`);
  await add('case-eight-columns', `SELECT id, ${eight.join(', ')} FROM local.events ORDER BY id`);
  const nullable = 'CASE WHEN id < 4 THEN name END';
  await add('case-key-sort-store',
    `SELECT id, ${nullable} AS x FROM local.events ORDER BY x ASC NULLS LAST, id`, [], 'aql', true,
    `SELECT id, ${nullable} AS x FROM local.events
|> ASSERT UNIQUE BY (id)
|> ORDER BY x ASC NULLS LAST
|> SERIALIZE FORMAT JSONL PRESERVE ORDER`);
  const dropped = 'SELECT id, name AS discarded, ' + nullable + ' AS x FROM local.events';
  await add('case-drop-key-sort-store',
    `SELECT id, ${nullable} AS x FROM local.events ORDER BY x ASC NULLS LAST, id`, [], 'aql', true,
    `${dropped}
|> DROP discarded
|> ASSERT UNIQUE BY (id)
|> ORDER BY x ASC NULLS LAST
|> SERIALIZE FORMAT JSONL PRESERVE ORDER`);
  await add('drop-store-without-case', 'SELECT id, name AS x FROM local.events ORDER BY id', [], 'aql', true,
    `SELECT id, name AS discarded, name AS x FROM local.events
|> DROP discarded
|> ASSERT UNIQUE BY (id)
|> SERIALIZE FORMAT JSONL ORDER BY id`);
  assert.equal(cases.length, 33);
  assert.deepEqual(cases.find(test => test.name === 'case-searched-int64-explicit')?.expectedRows,
    cases.find(test => test.name === 'case-searched-int64-select')?.expectedRows);
  return cases;
}
