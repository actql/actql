import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, rename, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {adoptNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {inspectNativeLocalSourceFixture, installedDistinctSourceFixture}
  from '../../../../scripts/test-native-local-source-result.mjs';

const queryConsumer = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';
const [directory, input, handoff, phase] = process.argv.slice(1);
const client = await connect({mode: 'local', durability: 'durable', installation: {directory}});
try {
  const saved = phase === 'cold' ? JSON.parse(await readFile(handoff, 'utf8')) : undefined;
  const submissionRef = saved?.submissionRef ?? client.newSubmission({nonce: 'physical-identifiers'});
  const run = saved ? await client.attach(saved.ref)
    : await client.start(JSON.parse(await readFile(input, 'utf8')), {submissionRef});
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, run.ref);
  const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
  assert.equal(state.status, 'succeeded');
  const original = {submissionRef, ref: run.ref, runId: state.run_id, rows: await run.result('answer').all()};
  if (saved) assert.deepEqual(original, saved);
  else await writeFile(handoff, JSON.stringify(original), {flag: 'wx'});
  console.log(JSON.stringify({pid: process.pid, runId: original.runId, rows: original.rows}));
} finally {await client.close();}
`;

export async function checkAdoptedDuckDbPhysicalIdentifiers({root, consumer, cli}: {
  root: string; consumer: string; cli: string;
}) {
  await mkdir(root, {mode: 0o700});
  const directory = join(root, 'project');
  const database = join(root, 'records.duckdb');
  const schema = 'schéma', table = 'tâble';
  const schemas = [schema, schema.normalize('NFD')];
  const tables = [table, table.normalize('NFD')];
  assert.notEqual(schemas[0], schemas[1]);
  assert.notEqual(tables[0], tables[1]);
  const packageDirectory = join(consumer, 'node_modules/@actql/local-node');
  const {DuckDBInstance}: typeof import('@duckdb/node-api') =
    createRequire(join(packageDirectory, 'package.json'))('@duckdb/node-api');
  const inventory = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
  try {
    const connection = await inventory.connect();
    try {
      // A distinct value for every spelling pair catches normalization of either identifier.
      for (const [index, spelling] of schemas.entries()) {
        await connection.run(`CREATE SCHEMA "${spelling}"`);
        for (const [column, name] of tables.entries()) {
          const relation = `"${spelling}"."${name}"`;
          await connection.run(`CREATE TABLE ${relation} (id DOUBLE NOT NULL, amount DOUBLE NOT NULL)`);
          await connection.run(`INSERT INTO ${relation} VALUES (3, ${10 * (index + 1) + column + 1})`);
        }
      }
    } finally {connection.closeSync();}
  } finally {inventory.closeSync();}

  const selected = await installedDistinctSourceFixture(await inspectNativeLocalSourceFixture(true), 'forward');
  const env = {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: cli};
  const [secondBinding] = selected.sourceOriginal.native.source.additional_sources ?? [];
  assert(secondBinding);
  await adoptNativeDuckDbSources({directory, checkedEnvironment: selected.environment,
    standardResultStore: true, resultNames: selected.expectedResults.map(result => result.resultName), environment: env,
    sources: [{database, schema: schemas[0], table: tables[0]},
      {database, schema: schemas[1], table: tables[1], sourceRef: secondBinding.source_ref}]}, packageDirectory);
  const input = join(root, 'program.json'), handoff = join(root, 'original.json');
  await writeFile(input, JSON.stringify(selected.program), {flag: 'wx'});
  const run = (phase: 'submit' | 'cold') => JSON.parse(execFileSync(process.execPath,
    ['--input-type=module', '-e', queryConsumer, directory, input, handoff, phase],
    {cwd: consumer, env, encoding: 'utf8', timeout: 30000}));
  const fresh = run('submit');
  assert.deepEqual(fresh.rows, [{id: 3, left_amount: 11, right_amount: 22}]);
  await rename(join(directory, 'records.duckdb'), join(directory, 'records.duckdb.withheld'));
  const cold = run('cold');
  assert.notEqual(cold.pid, fresh.pid);
  assert.equal(cold.runId, fresh.runId);
  assert.deepEqual(cold.rows, fresh.rows);
  return {duckdbPhysicalIdentifiers: {fresh, cold}};
}
