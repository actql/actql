// Create the two small, independently bound sources used by the public example.
import assert from 'node:assert/strict';
import {readFile, mkdir, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import type {JsonValue} from '../../scripts/historical-json.mjs';

type SourceName = 'left' | 'right';
type Row = {id: number; amount: number | null};
type Environment = Record<string, JsonValue> & {
  host_policy_profile: {capacity: Record<string, JsonValue>};
  schema_snapshots: {source_ref: string}[];
};

const canonical = (value: JsonValue): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}'
    : JSON.stringify(value);
const fixture = (name: string) => new URL(name, import.meta.url);
const rows = JSON.parse(await readFile(fixture('database-rows.json'), 'utf8')) as Record<SourceName, Row[]>;
const root = resolve('two-source-example-data');
await mkdir(root, {recursive: true});
const sourceProfilePaths = [];
let hostCapacityPolicy: Environment['host_policy_profile']['capacity'] | undefined;
for (const name of ['left', 'right'] as const) {
  const database = resolve(root, `${name}.duckdb`);
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    for (const row of rows[name]) {
      await (connection.run as (sql: string, values: Array<number | null>) => ReturnType<typeof connection.run>)(
        'INSERT INTO records VALUES (?, ?)', [row.id, row.amount]);
    }
  } finally { connection.closeSync(); instance.closeSync(); }
  const environment = JSON.parse(await readFile(fixture(`${name}.environment.json`), 'utf8')) as Environment;
  if (hostCapacityPolicy === undefined) hostCapacityPolicy = environment.host_policy_profile.capacity;
  else assert.deepEqual(environment.host_policy_profile.capacity, hostCapacityPolicy);
  const profile = resolve(root, `${name}.profile.json`);
  await writeFile(profile, canonical({version: 'actql-installed-duckdb-source/0.1',
    database, schema: 'main', table: 'records',
    sourceRef: environment.schema_snapshots[0].source_ref,
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    checkEnvironmentWire: canonical(environment),
    accountConfigurationWire: canonical({version: 'actql-execution-account-config/0.1',
      account_id: `example-${name}`, entries: [{entry_id: 'read-example-database',
        outcome: 'allow', principal: {all: true},
        connection: {any_of: ['local-database']}, resource: {any_of: [database]},
        operation: {any_of: ['read']}, exclusions: []}]}),
  }) + '\n');
  sourceProfilePaths.push(profile);
}
await writeFile(resolve(root, 'connection.json'), JSON.stringify({
  mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: resolve(root, 'actql-state'), sourceProfilePaths, hostCapacityPolicy},
}, null, 2) + '\n');
console.log('Created two independently bound DuckDB sources');
