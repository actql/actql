// Prepare the example databases and adopt the checked Source installation.
import assert from 'node:assert/strict';
import {readFile, mkdir, writeFile} from 'node:fs/promises';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {join, resolve} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import type {HostCapacityPolicy} from '@actql/node';
import type {adoptNativeDuckDbSources} from '../../scripts/fixtures/native-duckdb-query-adoption.mjs';

type CheckedEnvironment = NonNullable<Parameters<typeof adoptNativeDuckDbSources>[0]['checkedEnvironment']> &
  {host_policy_profile: {capacity: HostCapacityPolicy}};
type Row = {id: number; amount: number | null};
const names = ['left', 'right'] as const;
const fixture = (name: string) => new URL(name, import.meta.url);
const read = async (name: string) => JSON.parse(await readFile(fixture(name), 'utf8'));
const configuredHttps = process.argv[2] === '--https';
assert(process.argv.length === 2 || (configuredHttps && process.argv.length === 3));
const root = resolve('two-source-example-data');
const directory = resolve(root, configuredHttps ? 'https-state' : 'actql-state');
const checkedEnvironment: CheckedEnvironment = await read('two-source.environment.json');
const originals: CheckedEnvironment[] = await Promise.all(names.map(name => read(`${name}.environment.json`)));
for (const original of originals) {
  assert.deepEqual(original.host_policy_profile.capacity, checkedEnvironment.host_policy_profile.capacity);
}
const sources = names.map((name, index) => ({
  database: resolve(root, `${name}.duckdb`), schema: 'main', table: 'records',
  sourceRef: originals[index].connector_capabilities[0].source_ref,
}));
if (!configuredHttps) {
  const rows: Record<(typeof names)[number], Row[]> = await read('database-rows.json');
  await mkdir(root, {recursive: true});
  for (const [index, name] of names.entries()) {
    const instance = await DuckDBInstance.create(sources[index].database, {storage_compatibility_version: 'v1.0.0'});
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
      for (const row of rows[name]) {
        await (connection.run as (sql: string, values: Array<number | null>) => ReturnType<typeof connection.run>)(
          'INSERT INTO records VALUES (?, ?)', [row.id, row.amount]);
      }
    } finally {connection.closeSync(); instance.closeSync();}
  }
}
const checkout = process.env.ACTQL_CHECKOUT;
assert(checkout, 'Set ACTQL_CHECKOUT to the checkout used to prepare the packages');
const setup = pathToFileURL(join(checkout, 'scripts/fixtures/native-duckdb-query-adoption.mjs'));
const {adoptNativeDuckDbSources: adopt}: {adoptNativeDuckDbSources: typeof adoptNativeDuckDbSources} = await import(setup.href);
const packageDirectory = fileURLToPath(new URL('./', import.meta.resolve('@actql/local-node')));
const [left, right] = sources;
await adopt({directory, sources: [left, right],
  checkedEnvironment, capacity: checkedEnvironment.host_policy_profile.capacity,
  resultNames: ['joined'], configuredHttps,
  environment: {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: process.env.ACTQL_NATIVE_LOCAL_CLI ?? 'actql'},
}, packageDirectory);
if (!configuredHttps) {
  await writeFile(resolve(root, 'connection.json'), JSON.stringify({
    mode: 'local', owner: 'local', durability: 'durable', installation: {directory},
  }, null, 2) + '\n', {flag: 'wx'});
}
console.log('Adopted two independently bound DuckDB sources');
