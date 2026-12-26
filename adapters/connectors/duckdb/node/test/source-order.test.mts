import test from 'node:test';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile} from 'node:fs/promises';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {join} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {canonical, typedCatalog} from './typed-catalog.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';

const root = fileURLToPath(new URL('../../../../..', import.meta.url));

test('checked DuckDB Source order and limit generate SQL with explicit NULL order and a key tiebreaker', async () => {
  const exec = promisify(execFile);
  await exec('moon', ['build', '--target', 'js', '--release', 'src/connectors/duckdb/conformance'], {cwd: root});
  const moon: {
    nativeSourceOrderSql(environment: string, cid: string, program: string): string[];
    nativeSourceOrderPrepare(environment: string, cid: string, program: string): object;
    nativeSourceOrderStatements(prepared: object): string[];
    nativeSourceOrderReceive(prepared: object, registry: string, values: string,
      fragment: string, full: string[], slice: string[]): number;
  } =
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
  const environment = typedCatalog(seed, {type: 'number', nullable: true}, {key: true, limit: true});
  const prepared = moon.nativeSourceOrderPrepare(canonical(environment), environment.evidence_bundle_cid, program(steps));
  const [validation, slice, fields, counts] = moon.nativeSourceOrderStatements(prepared);
  const [registry, values, fragment] = await pinnedEngineContracts(root);
  const receive = (full: unknown[], result: unknown[]) => moon.nativeSourceOrderReceive(
    prepared, registry, values, fragment, full.map(canonical), result.map(canonical));
  assert.equal(validation, 'SELECT "amount", "id" FROM "main"."records"');
  assert.match(slice, /ORDER BY CAST\("amount" AS DOUBLE\) DESC NULLS FIRST, CAST\("id" AS DOUBLE\) ASC NULLS LAST LIMIT 2 OFFSET 1$/u);

  const db = await DuckDBInstance.create(':memory:');
  const connection = await db.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (7, 9), (5, 8), (4, NULL), (2, 9)');
    await connection.run('BEGIN TRANSACTION');
    const witness = async () => (await connection.runAndReadAll(counts)).getRows();
    assert.deepEqual((await connection.runAndReadAll(fields)).getRows(), []);
    assert.deepEqual(await witness(), [[4n, 4n, 0n]]);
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
    assert.equal(receive(full, result), 2);
    assert.equal(receive(result, result), -1, 'the slice alone cannot attest the full input count');
    assert.equal(receive([...full, full[0]], result), -1, 'duplicate input keys cannot attest total order');
    await connection.run("UPDATE records SET amount = '-Infinity'::DOUBLE WHERE id = 5");
    assert.deepEqual(await witness(), [[4n, 4n, 1n]]);
    await connection.run('UPDATE records SET amount = 8, id = 7 WHERE id = 5');
    assert.deepEqual(await witness(), [[4n, 3n, 0n]]);
    await connection.run('ROLLBACK');
    await connection.run('ALTER TABLE records RENAME TO original_records');
    await connection.run('CREATE VIEW records AS SELECT * FROM original_records');
    assert.deepEqual(await witness(), [], 'a view cannot attest a repeatable base table');
  } finally {
    connection.closeSync();
    db.closeSync();
  }
});
