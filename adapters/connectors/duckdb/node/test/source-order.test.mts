import test from 'node:test';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile} from 'node:fs/promises';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {join} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {canonical, typedCatalog} from './typed-catalog.mjs';

const root = fileURLToPath(new URL('../../../../..', import.meta.url));

test('checked DuckDB Source order and limit generate SQL with explicit NULL order and a key tiebreaker', async () => {
  const exec = promisify(execFile);
  await exec('moon', ['build', '--target', 'js', '--release', 'src/connectors/duckdb/conformance'], {cwd: root});
  const moon: {nativeSourceOrderSql(environment: string, cid: string, program: string): string[]} =
    await import(pathToFileURL(join(root, '_build/js/release/build/connectors/duckdb/conformance/conformance.js')).href);
  const seed = JSON.parse(await readFile(join(root,
    'adapters/host-node/fixtures/query-amount-environment.json'), 'utf8')) as Parameters<typeof typedCatalog>[0];
  const program = (steps: unknown[]) => JSON.stringify({
    version: 'actql/0.1', id: 'p', params: {minimum: {type: 'number', nullable: false}},
    stages: [{id: 'a', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
      steps, results: {r: {from: 'picked', fields: ['id', 'amount']}}}],
    results: {out: {from: {stage: 'a', result: 'r'}}},
  });
  const steps = [
    {sort: [{field: 'amount', dir: 'desc', nulls: 'first'}], as: 'ordered'},
    {take: {count: 2, offset: {$param: 'minimum'}}, as: 'picked'},
  ];
  const sql = (key: boolean, limit: boolean, authored: unknown[] = steps) => {
    const environment = typedCatalog(seed, {type: 'number', nullable: true}, {key, limit});
    return moon.nativeSourceOrderSql(canonical(environment), environment.evidence_bundle_cid, program(authored));
  };
  assert.deepEqual(sql(true, false), []);
  assert.deepEqual(sql(true, true, [{filter: 'id > $minimum', as: 'filtered'}, ...steps]), []);
  const [validation, slice] = sql(true, true);
  assert.equal(validation, 'SELECT "amount", "id" FROM "main"."records"');
  assert.match(slice, /ORDER BY CAST\("amount" AS DOUBLE\) DESC NULLS FIRST, CAST\("id" AS DOUBLE\) ASC NULLS LAST LIMIT 2 OFFSET 1$/u);

  const db = await DuckDBInstance.create(':memory:');
  const connection = await db.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (7, 9), (5, 8), (4, NULL), (2, 9)');
    await connection.run('BEGIN TRANSACTION');
    const full = (await connection.runAndReadAll(validation)).getRowObjects();
    assert.equal(full.length, 4);
    const keys = new Set();
    for (const row of full) {
      assert.ok(typeof row.id === 'number' && Number.isFinite(row.id));
      assert.ok(row.amount === null || (typeof row.amount === 'number' && Number.isFinite(row.amount)));
      assert.ok(!keys.has(row.id));
      keys.add(row.id);
    }
    const result = (await connection.runAndReadAll(slice)).getRowObjects();
    assert.deepEqual(result, [{id: 2, amount: 9}, {id: 7, amount: 9}]);
    assert.equal(result.length, Math.min(full.length - 1, 2));
    await connection.run('ROLLBACK');
  } finally {
    connection.closeSync();
    db.closeSync();
  }
});
