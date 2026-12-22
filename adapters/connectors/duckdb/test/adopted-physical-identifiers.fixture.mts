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
import {createServer} from 'node:https';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
const [directory, input, handoff, phase, mode, certificate, key] = process.argv.slice(1);

async function readOriginal(options) {
  const client = await connect(options);
  try {
    const saved = phase === 'cold' ? JSON.parse(await readFile(handoff, 'utf8')) : undefined;
    const submissionRef = saved?.submissionRef ?? client.newSubmission({nonce: 'physical-identifiers'});
    const program = JSON.parse(await readFile(input, 'utf8'));
    const run = saved ? await client.attach(saved.ref) : await client.start(program, {submissionRef});
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
    assert.equal(state.status, 'succeeded');
    const original = {submissionRef, ref: run.ref, runId: state.run_id, rows: await run.result('answer').all()};
    if (saved) {
      assert.deepEqual(original, saved);
      const replay = await client.start(program, {submissionRef});
      assert.deepEqual(replay.ref, run.ref);
      assert.equal((await replay.status()).status, 'succeeded');
    } else await writeFile(handoff, JSON.stringify(original), {flag: 'wx'});
    console.log(JSON.stringify({pid: process.pid, runId: original.runId, rows: original.rows}));
  } finally {await client.close();}
}

if (mode === 'local') {
  await readOriginal({mode, durability: 'durable', installation: {directory}});
} else {
  const [account, cert, privateKey] = await Promise.all(
    [join(directory, 'source/account.json'), certificate, key].map(path => readFile(path)));
  const host = await openInstalledRemoteHttpHost({directory,
    authorization: {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
      currentAccount: principal => principal === 'operator' ? account : undefined},
    authenticate: header => header === 'Bearer physical-identifiers' ? 'operator' : undefined});
  const server = createServer({cert, key: privateKey}, host.handler);
  try {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    await readOriginal({mode: 'remote', durability: 'durable', token: 'physical-identifiers',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise((resolve, reject) =>
        server.close(error => error ? reject(error) : resolve()));
    } finally {await host.close();}
  }
}
`;

export async function checkAdoptedDuckDbPhysicalIdentifiers({root, consumer, cli}: {
  root: string; consumer: string; cli: string;
}) {
  await mkdir(root, {mode: 0o700});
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
  const cert = join(root, 'localhost.crt'), key = join(root, 'localhost.key');
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-days', '1',
    '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1',
    '-keyout', key, '-out', cert], {stdio: 'ignore'});
  const env = {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: cli, NODE_EXTRA_CA_CERTS: cert};
  const [secondBinding] = selected.sourceOriginal.native.source.additional_sources ?? [];
  assert(secondBinding);
  const wholeProgram = {
    ...selected.program,
    // Keep both checked sources unfiltered so this variant selects Whole reads.
    stages: selected.program.stages.map((stage, index) =>
      index < 2 ? {...stage, steps: stage.steps.slice(1)} : stage),
  };
  const observations = [];
  for (const [sourcePath, program] of [['query', selected.program], ['whole', wholeProgram]] as const) {
    const input = join(root, sourcePath + '.json');
    await writeFile(input, JSON.stringify(program), {flag: 'wx'});
    for (const mode of ['local', 'https'] as const) {
      const directory = join(root, mode + '-' + sourcePath);
      const handoff = join(directory, 'original.json');
      await adoptNativeDuckDbSources({directory, checkedEnvironment: selected.environment,
        standardResultStore: true, resultNames: selected.expectedResults.map(result => result.resultName),
        environment: env, configuredHttps: mode === 'https',
        sources: [{database, schema: schemas[0], table: tables[0]},
          {database, schema: schemas[1], table: tables[1], sourceRef: secondBinding.source_ref}]}, packageDirectory);
      const run = (phase: 'submit' | 'cold') => JSON.parse(execFileSync(process.execPath,
        ['--input-type=module', '-e', queryConsumer, directory, input, handoff, phase, mode, cert, key],
        {cwd: consumer, env, encoding: 'utf8', timeout: 30000}));
      const fresh = run('submit');
      assert.deepEqual(fresh.rows, [{id: 3, left_amount: 11, right_amount: 22}]);
      await rename(join(directory, 'records.duckdb'), join(directory, 'records.duckdb.withheld'));
      const cold = run('cold');
      assert.notEqual(cold.pid, fresh.pid);
      assert.equal(cold.runId, fresh.runId);
      assert.deepEqual(cold.rows, fresh.rows);
      observations.push({mode, sourcePath, fresh, cold});
    }
  }
  return {duckdbPhysicalIdentifiers: observations};
}
