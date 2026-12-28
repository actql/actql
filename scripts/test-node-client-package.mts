import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {readdirSync} from 'node:fs';
import {copyFile, mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {machineCid} from './actql-spec-family.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {packedClientPackage} from './packed-client-packages.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {assertRemoteBrowserDependencyBoundary} from './installed-interface-correspondence.mjs';
import {linkedMoonJsSource} from './build-sdk-package.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';
import {groupedQueryCases, quotedLeadQuery} from './fixtures/grouped-query-programs.mjs';
import {writeNativeDuckDbSources} from './fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from './fixtures/native-local-adoption.mjs';
import {openNativeGraphSourceHost} from './fixtures/native-graph-source-host.mjs';
import {graphRowSourceSuccesses} from './fixtures/graph-row-source-input.mjs';
import {graphAnyDirectionSuccesses} from './fixtures/graph-any-direction-source-input.mjs';
import {carrierContinuationSuccesses} from './fixtures/carrier-continuation-source-input.mjs';

import type {AddressInfo} from 'node:net';
import type {OpenOptions, RunReference} from '@actql/node';
import type {HostCapacityPolicy} from '../packages/local-node/http-host.d.ts';

type QueryInputs = [text: string, relation: string, inputName: string,
  inputJson: string, fieldsJson: string, programId: string];
interface QueryFrontend {
  compileValuesQueryJson(...args: QueryInputs): string;
  compileCapturedQueryJson(...args: [...QueryInputs, environment: string, environmentCid: string]): string;
  compileTwoValuesSetQueryJson(text: string, left: string, leftJson: string, leftFields: string,
    right: string, rightJson: string, rightFields: string, programId: string): string;
}
type DerivedProgram = {stages: {steps: {derive?: Record<string, unknown>}[]}[]};
type SourceFixtureEnvironment = NonNullable<
  Parameters<typeof writeNativeDuckDbSources>[0]['checkedEnvironment']
> & {host_policy_profile: {capacity: HostCapacityPolicy}};
const repository = fileURLToPath(new URL('../', import.meta.url));
const projectionOnly = process.argv.includes('--projection-only');
const graphOnly = !projectionOnly && process.argv.includes('--graph-only');
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// The installation, states and bundles of this run; removed after it passed.
const scratch = await createOwnedScratch({parent: join(repository, '..', '.codex-scratch'),
  prefix: 'node-client-package-', label: 'packed Node Client',
  digests: () => readdirSync(root).filter(name => name.endsWith('.tgz'))
    .sort()});
const root: string = scratch.path;
const cache = join(build, 'npm-cache');
const environment: NodeJS.ProcessEnv = {...process.env, npm_config_cache: cache};

async function adoptDistributionDuckDb(options: Parameters<typeof writeNativeDuckDbSources>[0]) {
  const {runtime, configurationDirectory} = await writeNativeDuckDbSources(options,
    join(root, 'node_modules', '@actql', 'local-node'));
  const path = join(configurationDirectory, 'source-installation.json');
  const source = JSON.parse(await readFile(path, 'utf8'));
  // Retain the existing Local adaptive search bounds. The Native CLI's
  // one-query fixture has a smaller search than this distribution matrix.
  source.native.source.search = {max_offers: 100, max_strategies: 100, max_work: 10000, max_revisions: 10};
  await writeFile(path, canonicalText(source));
  await adoptNativeLocalForTest({runtime, directory: options.directory, configurationDirectory, environment});
}

function run(command: string, args: readonly string[], cwd: string) {
  const timeout = command === 'npm' && args[0] === 'pack' ? 180000
    : command === 'npm' && args[0] === 'install' ? 120000 : 30000;
  const result = spawnSync(command, args, {cwd, env: environment,
    encoding: 'utf8', timeout});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

function runAsync(command: string, args: readonly string[], cwd: string, extraEnvironment: NodeJS.ProcessEnv = {}) {
  return new Promise<string>((resolve, reject) => {
    const child = spawn(command, args, {cwd,
      env: {...environment, ...extraEnvironment}});
    let output = '';
    child.stdout.setEncoding('utf8').on('data', chunk => { output += chunk; });
    child.stderr.setEncoding('utf8').on('data', chunk => { output += chunk; });
    child.on('error', reject);
    child.on('close', code => code === 0 ? resolve(output) :
      reject(new Error(`${command} ${args.join(' ')} failed:\n${output}`)));
  });
}

// Historical parser tests remain internal fixture checks. Installed Programs
// use independent JSON machine input; no compatibility text entry is exposed.
if (!graphOnly) {
  const parserBridges = ['aql_text_test_bridge', 'query_program_test_bridge'];
  const parserArtifacts = run('moon', ['build', '--target', 'js', '--debug', '--frozen',
    '--output-json', ...parserBridges.map(owner => 'src/' + owner)], repository);
  for (const owner of parserBridges) {
    stageNodeRuntime(owner, linkedMoonJsSource(parserArtifacts, owner), repository, 'debug');
  }
  run('node', ['--test', 'scripts/aql-text.test.mjs', 'scripts/query-program.test.mjs'], repository);
}

for (const name of ['client-wire', 'sdk', 'local-node',
  'node']) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
}
const sdk = join(root, 'actql-sdk-0.0.0-development.tgz');
const node = join(root, 'actql-node-0.0.0-development.tgz');
const wire = join(root, 'actql-client-wire-0.0.0-development.tgz');
const local = join(root, 'actql-local-node-0.0.0-development.tgz');
await writeFile(join(root, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save',
  wire, sdk, local, node],
  root);
assert.deepEqual((await readdir(join(root, 'node_modules', '@actql'))).sort(),
  ['client-wire', 'local-node', 'node', 'sdk']);
for (const name of ['client-host.generated.js',
  'client-host.generated.d.ts']) {
  assert((await readFile(join(root, 'node_modules', '@actql',
    'client-wire', name), 'utf8')).length > 0);
}
for (const name of ['host-port.mjs', 'host-port.d.mts']) {
  assert((await readFile(join(root, 'node_modules', '@actql',
    'sdk', name), 'utf8')).length > 0);
}
// Exercise the explicit Host policy through actual installed package exports,
// including the lazy Node entrypoint and the declarations shipped with them.
for (const name of ['host-capacity-policy-public.test.mjs', 'host-capacity-policy-scope.mjs']) {
  await writeFile(join(root, name), await readFile(join(repository, 'scripts/fixtures', name)));
}
await runAsync('node', ['--test', 'host-capacity-policy-public.test.mjs'], root, {
  ACTQL_TEST_HOST_CAPACITY_ADOPTER: join(repository, 'scripts/fixtures/host-capacity-policy-scope.mjs'),
});
await writeFile(join(root, 'host-policy.typecheck.mts'), await readFile(
  join(repository, 'packages/node/host-policy.typecheck.mts')));
run('node', [join(repository, 'node_modules/typescript/bin/tsc'), '--noEmit',
  '--strict', '--module', 'NodeNext', '--moduleResolution', 'NodeNext',
  '--target', 'ES2022', '--lib', 'ES2022,DOM,ES2024.String', '--types', 'node',
  '--typeRoots', join(repository, 'node_modules/@types'), 'host-policy.typecheck.mts'], root);
// Run the same keyed Graph Program in both the distribution and projection smokes.
await copyFile(join(repository, 'scripts/fixtures/graph-parallel.program.json'), join(root, 'graph-parallel.json'));
await copyFile(join(repository, 'scripts/fixtures/node-client-graph-smoke.mjs'), join(root, 'node-client-graph-smoke.mjs'));
run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], root);
if (!projectionOnly) {
  const ordinaryGraph = [
    graphRowSourceSuccesses.find(item => item.name === 'graph-node-rows-json-control'),
    graphAnyDirectionSuccesses.find(item => item.name === 'graph-any-direction-json-fixed'),
    carrierContinuationSuccesses.find(item => item.name === 'carrier-continuation-json-events-control'),
  ];
  assert(ordinaryGraph.every(item => item?.format === 'json' && item.sourceReadCount === 0));
  const nativeCli = environment.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(nativeCli, 'Ordinary Native Graph reads use the same-version installed CLI');
  const nativeRuntime = await nativeLocalAdoptionRuntimeForTest(
    join(root, 'node_modules', '@actql', 'local-node', '_build', 'local-runtime'));
  await writeFile(join(root, 'ordinary-graph.json'), JSON.stringify(ordinaryGraph));
  await writeFile(join(root, 'ordinary-graph.mjs'), `
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {connect} from '@actql/node';
const [nativeCli] = process.argv.slice(2);
const cases = JSON.parse(await readFile('ordinary-graph.json', 'utf8'));
async function checkColumns(result, expected, label) {
  const {columns} = await result.describe();
  assert.deepEqual(columns.map(({name, contract}) => ({name, contract})), expected.columns, label);
}
for (const input of cases) {
  const client = await connect({mode: 'local', installation: {directory: '.state-' + input.name}});
  try {
    const execution = await client.startSource(input.text, {format: input.format, requestId: 'req-' + input.name});
    assert.equal((await execution.wait()).status, 'succeeded', input.name);
    for (const [name, expected] of Object.entries(input.results)) {
      const result = execution.result(name);
      assert.deepEqual(await result.all(), expected.rows, input.name);
      await checkColumns(result, expected, input.name);
    }
    assert.deepEqual(await client.sql('SELECT 1 AS n').all(), [{n: 1}]);
  } finally { await client.close(); }

  const directory = resolve('cli-' + input.name);
  const stateDirectory = join(directory, '.actql');
  await mkdir(directory, {mode: 0o700});
  await writeFile(join(directory, 'program.json'), input.text, {flag: 'wx'});
  const native = (...args) => execFileSync(nativeCli, ['--mode', 'local', '--state-dir', stateDirectory, ...args],
    {cwd: directory, encoding: 'utf8', timeout: 30000});
  const nonce = 'req-' + input.name;
  native('adopt', '--json');
  await writeFile(join(directory, 'submission.json'), native('new-submission', '--request-id', nonce), {flag: 'wx'});
  const state = JSON.parse(native('run', '--program-file', 'program.json', '--format', input.format, '--json',
    '--submission-ref-file', 'submission.json', '--request-id', nonce, '--operation-attempt-id', nonce));
  assert.equal(state.status, 'succeeded', input.name);
  for (const [name, expected] of Object.entries(input.results)) {
    const rows = native('result', state.run_id, '--result', name, '--format', 'jsonl');
    assert.deepEqual(rows.trimEnd().split('\\n').map(line => JSON.parse(line)), expected.rows, input.name);
  }
  // The public SDK describes the Result published by the CLI on the same Run.
  // JSONL carries the rows. This observation also checks the saved column types.
  const retained = JSON.parse(native('lookup-submission', '--submission-ref-file', 'submission.json'));
  assert.equal(retained.phase, 'ready');
  const cold = await connect({mode: 'local', installation: {directory: stateDirectory}});
  try {
    const original = await cold.attach(retained.ref);
    assert.equal((await original.status()).run_id, state.run_id);
    for (const [name, expected] of Object.entries(input.results)) {
      await checkColumns(original.result(name), expected, input.name);
    }
  } finally { await cold.close(); }
}
console.log('packed ordinary Local Graph and Events passed in the SDK and CLI', cases.length);
`);
  await runAsync(process.execPath, ['ordinary-graph.mjs', nativeCli], root,
    {ACTQL_NATIVE_LOCAL_RUNTIME: nativeRuntime});
  await writeFile(join(root, 'graph-client.mjs'), `
import {connect} from '@actql/node';
import {checkCurrentGraph} from './node-client-graph-smoke.mjs';
const [directory, endpoint] = process.argv.slice(2);
const client = await connect(endpoint === undefined
  ? {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}}
  : {mode: 'remote', endpoint, token: 'fixture-token', durability: 'durable'});
try { await checkCurrentGraph(client, endpoint === undefined ? 'local' : 'remote'); }
finally { await client.close(); }
`);
  const localDirectory = join(root, 'graph-local-state');
  const remoteDirectory = join(root, 'graph-remote-state');
  const fixture = {sourceOnly: true, standardResultStore: true, installation: root,
    cases: [{results: {answer: {}}}], observeDispatch() {}};
  await openNativeGraphSourceHost({...fixture, stateDirectory: localDirectory}, async () => {});
  await runAsync(process.execPath, ['graph-client.mjs', localDirectory], root);
  const installedRequire = createRequire(join(root, 'package.json'));
  const {openInstalledRemoteHttpHost: openAdoptedHost}: typeof import('../packages/local-node/http-host.mjs') =
    await import(pathToFileURL(installedRequire.resolve('@actql/local-node/http-host')).href);
  const graphHost = await openNativeGraphSourceHost({...fixture, stateDirectory: remoteDirectory}, openAdoptedHost);
  const graphServer = createServer({key: await readFile(join(root, 'remote.key')),
    cert: await readFile(join(root, 'remote.crt'))}, graphHost.handler);
  try {
    await new Promise<void>((resolve, reject) => {
      graphServer.once('error', reject);
      graphServer.listen(0, '127.0.0.1', resolve);
    });
    const address = graphServer.address();
    assert(address && typeof address === 'object');
    await runAsync(process.execPath, ['graph-client.mjs', remoteDirectory, `https://127.0.0.1:${address.port}/`], root,
      {NODE_EXTRA_CA_CERTS: join(root, 'remote.crt')});
  } finally {
    graphServer.closeAllConnections();
    try {
      if (graphServer.listening) await new Promise<void>((resolve, reject) =>
        graphServer.close(error => error ? reject(error) : resolve()));
    } finally { assert.deepEqual(await graphHost.close(), {pending: false}); }
  }
  console.log('packed Graph Local and HTTPS smoke passed');
}
if (graphOnly) {
  scratch.passed();
  process.exit(0);
}
const machineValues = await readFile(join(repository, 'packages/sdk/fixtures/values.json'), 'utf8');
await writeFile(join(root, 'values.json'), machineValues);
const sourceProgram = await readFile(join(repository,
  'adapters/connectors/duckdb/node/examples/program.json'), 'utf8');
await writeFile(join(root, 'source-program.json'), sourceProgram);
const queryFrontend: QueryFrontend = await import(pathToFileURL(join(repository,
  '_build/js/debug/build/query_program_test_bridge/query_program_test_bridge.js')).href);
const pairExpectedProgram = JSON.parse(await readFile(join(repository,
  'spec/frontend/fixtures/query-pair.expected-program.json'), 'utf8'));
const pairExpectedRows = JSON.parse(await readFile(join(repository,
  'spec/frontend/fixtures/query-pair.expected-rows.json'), 'utf8'));
const pairRows = (await readFile(join(repository,
  'spec/frontend/fixtures/orders.jsonl'), 'utf8')).trim()
  .split('\n').map(line => JSON.parse(line));
const pairSql = await readFile(join(repository,
  'spec/frontend/fixtures/query-pair.standard.sql'), 'utf8');
const pairSchema = pairExpectedProgram.stages[0].inputs.orders.schema;
const pairValues = {values: {schema: pairSchema, rows: pairRows}, as: 'orders'};
const pairQuery = queryFrontend.compileValuesQueryJson(pairSql,
  'orders', 'orders', JSON.stringify(pairValues),
  JSON.stringify(Object.keys(pairSchema)), 'fixture.query_pair');
assert.notEqual(pairQuery, '');
await writeFile(join(root, 'query-pair.json'), pairQuery);
await writeFile(join(root, 'query-pair.expected-rows.json'),
  JSON.stringify(pairExpectedRows));
const valuesStep = JSON.parse(machineValues).stages[0].steps[0];
const valuesQuery = queryFrontend.compileValuesQueryJson(
  'SELECT * FROM rows', 'rows', 'selected', JSON.stringify(valuesStep),
  JSON.stringify(['id']), 'fixture.values_query');
assert.notEqual(valuesQuery, '');
await writeFile(join(root, 'query-values.json'), valuesQuery);
const nestedRows = [{id: 1, items: [2, null], v: [1, 2]},
  {id: 2, items: [], v: [3, 4]}];
const nestedValues = {values: {schema: {
  id: {type: 'number', nullable: false},
  items: {type: 'array', nullable: true,
    items: {type: 'number', nullable: true}, max_items: 2},
  v: {type: 'vector', dimensions: 2, nullable: false}},
rows: nestedRows}, as: 'selected'};
const nestedQuery = queryFrontend.compileValuesQueryJson(
  'SELECT * FROM rows', 'rows', 'selected', JSON.stringify(nestedValues),
  JSON.stringify(['id', 'items', 'v']), 'fixture.nested_values_query');
assert.notEqual(nestedQuery, '');
await writeFile(join(root, 'query-nested-values.json'), nestedQuery);
const projectionValues = {values: {schema: {
  x: {type: 'number', nullable: false}}, rows: [{x: 2}, {x: 1}]}, as: 'rows'};
for (const [name, source] of [
  ['plain-select-where', 'FROM rows |> SELECT x |> WHERE x > 0 |> ORDER BY x'],
  ['set-select-where', 'FROM rows |> SET x = x |> SELECT x '
    + '|> WHERE x > 0 |> ORDER BY x'],
  ['set-select-extend', 'FROM rows |> SET x = x |> SELECT x '
    + '|> EXTEND x + 1 AS z |> SELECT z |> ORDER BY z'],
  ['equal-selected-expressions',
    'SELECT x + 1 AS a, x + 1 AS b FROM rows ORDER BY x + 1'],
  ['distinct-equal-selected-expressions',
    'SELECT DISTINCT x + 1 AS a, x + 1 AS b FROM rows ORDER BY x + 1'],
]) {
  const program = queryFrontend.compileValuesQueryJson(source, 'rows', 'rows',
    JSON.stringify(projectionValues), '["x"]', 'fixture.' + name);
  assert.notEqual(program, '', name);
  await writeFile(join(root, name + '.json'), program);
}
const computedValuesQuery = queryFrontend.compileValuesQueryJson(
  'SELECT id FROM rows WHERE id > 1', 'rows', 'selected',
  JSON.stringify(valuesStep), JSON.stringify(['id']),
  'fixture.computed_values_query');
assert.notEqual(computedValuesQuery, '');
await writeFile(join(root, 'query-computed-values.json'),
  computedValuesQuery);
const fullUsingValuesQuery = queryFrontend.compileValuesQueryJson(
  'WITH chosen AS (SELECT DISTINCT id FROM rows) '
    + 'SELECT id FROM chosen AS l FULL JOIN chosen AS r USING (id)',
  'rows', 'selected', JSON.stringify(valuesStep), JSON.stringify(['id']),
  'fixture.full_using_values');
assert.notEqual(fullUsingValuesQuery, '');
await writeFile(join(root, 'query-full-using-values.json'),
  fullUsingValuesQuery);
const aliasRows = {values: {schema: {
  x: {type: 'number', nullable: false},
  y: {type: 'number', nullable: false}},
rows: [{x: 2, y: 1}, {x: 1, y: 2}]}, as: 'rows'};
for (const [name, sql] of [
  ['pipe-swap', 'FROM rows AS before |> SET x = y, y = x '
    + '|> SELECT before.x AS old_x, before.y AS old_y, x, y'],
  ['pipe-drop-old', 'FROM rows AS before |> DROP x '
    + '|> SELECT before.x AS old_x, y'],
]) {
  const query = queryFrontend.compileValuesQueryJson(sql,
    'rows', 'rows', JSON.stringify(aliasRows), JSON.stringify(['x', 'y']),
    'fixture.' + name);
  assert.notEqual(query, '', name);
  await writeFile(join(root, name + '.json'), query);
}
const nullOrderRows = {values: {schema: {
  a: {type: 'number', nullable: true}},
rows: [{a: null}, {a: 1}, {a: 2}]}, as: 'rows'};
for (const [name, direction] of [
  ['null-order-asc', 'ASC'], ['null-order-desc', 'DESC'],
]) {
  const query = queryFrontend.compileValuesQueryJson(
    `SELECT a FROM rows ORDER BY a ${direction}`,
    'rows', 'rows', JSON.stringify(nullOrderRows),
    JSON.stringify(['a']), 'fixture.' + name);
  assert.notEqual(query, '', name);
  await writeFile(join(root, name + '.json'), query);
}
const pagedQuery = queryFrontend.compileValuesQueryJson(
  'SELECT a FROM rows ORDER BY a ASC LIMIT 2 OFFSET 1',
  'rows', 'rows', JSON.stringify(nullOrderRows),
  JSON.stringify(['a']), 'fixture.paged_query');
assert.notEqual(pagedQuery, '');
await writeFile(join(root, 'paged-query.json'), pagedQuery);
for (const [name, rows, expected] of [
  ['count-nullable', [{x: 1}, {x: null}, {x: 2}],
    [{present: 2, total: 3}]],
  ['count-variety', [{x: 1}, {x: null}, {x: 2}, {x: 2}],
    [{matched: 2, distinct_x: 2, smallest: 1, largest: 2}]],
  ['count-empty', [], [{total: 0}]],
] as const) {
  const values = {values: {schema: {
    x: {type: 'number', nullable: true}}, rows}, as: 'rows'};
  const sql = name === 'count-empty'
    ? 'SELECT COUNT(*) AS total FROM rows'
    : name === 'count-variety'
      ? 'SELECT COUNTIF(x > 1) AS matched, '
        + 'COUNT(DISTINCT x) AS distinct_x, MIN(x) AS smallest, '
        + 'MAX(x) AS largest FROM rows'
      : 'SELECT COUNT(x) AS present, COUNT(*) AS total FROM rows';
  const query = queryFrontend.compileValuesQueryJson(sql,
    'rows', 'rows', JSON.stringify(values), JSON.stringify(['x']),
    'fixture.' + name);
  assert.notEqual(query, '', name);
  await writeFile(join(root, name + '.json'), query);
  await writeFile(join(root, name + '-expected.json'), JSON.stringify(expected));
}
const numericAggregateValues = {values: {schema: {
  x: {type: 'number', nullable: true}},
rows: [{x: 1}, {x: null}, {x: 2}, {x: 2}]}, as: 'rows'};
const numericAggregateQuery = queryFrontend.compileValuesQueryJson(
  'SELECT SUM(x) AS total, AVG(x) AS average FROM rows',
  'rows', 'rows', JSON.stringify(numericAggregateValues),
  JSON.stringify(['x']), 'fixture.numeric_aggregate');
assert.notEqual(numericAggregateQuery, '');
await writeFile(join(root, 'numeric-aggregate.json'), numericAggregateQuery);
const emptyNumericAggregateQuery = queryFrontend.compileValuesQueryJson(
  'SELECT SUM(x) AS total, AVG(x) AS average FROM rows',
  'rows', 'rows', JSON.stringify({
    ...numericAggregateValues,
    values: {...numericAggregateValues.values, rows: []},
  }), JSON.stringify(['x']), 'fixture.empty_numeric_aggregate');
assert.notEqual(emptyNumericAggregateQuery, '');
await writeFile(join(root, 'numeric-aggregate-empty.json'),
  emptyNumericAggregateQuery);
const numericWindowValues = {values: {schema: {
  id: {type: 'number', nullable: false},
  x: {type: 'number', nullable: true}},
rows: [{id: 1, x: 1}, {id: 2, x: null},
  {id: 3, x: 2}, {id: 4, x: 2}]}, as: 'rows'};
const numericWindowQuery = queryFrontend.compileValuesQueryJson(
  'SELECT id, SUM(x) OVER (ORDER BY id '
    + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS total, '
    + 'AVG(x) OVER (ORDER BY id '
    + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS average '
    + 'FROM rows',
  'rows', 'rows', JSON.stringify(numericWindowValues),
  JSON.stringify(['id', 'x']), 'fixture.numeric_window');
assert.notEqual(numericWindowQuery, '');
await writeFile(join(root, 'numeric-window.json'), numericWindowQuery);
for (const [name, sql] of [
  ['alias-order', 'SELECT x AS y FROM rows ORDER BY y'],
  ['hidden-order', 'SELECT x FROM rows ORDER BY y'],
  ['alias-expression-order', 'SELECT x AS y FROM rows ORDER BY y + 1'],
  ['computed-alias-expression-order',
    'SELECT x + 1 AS z FROM rows ORDER BY z + 1'],
  ['qualified-input-expression-order',
    'SELECT x AS y FROM rows AS t ORDER BY t.y + 1'],
]) {
  const query = queryFrontend.compileValuesQueryJson(sql, 'rows', 'rows',
    JSON.stringify(aliasRows), JSON.stringify(['x', 'y']),
    `fixture.${name}`);
  assert.notEqual(query, '', name);
  if (name === 'computed-alias-expression-order') {
    const program: DerivedProgram = JSON.parse(query);
    const derivations = program.stages.flatMap(stage => stage.steps.flatMap(
      step => Object.entries(step.derive ?? {})));
    assert.equal(derivations.filter(([field]) =>
      field.startsWith('aql_query_expr_')).length, 1);
    const hidden = derivations.filter(([field]) =>
      field.startsWith('aql_query_sort_'));
    assert.equal(hidden.length, 1);
    assert.match(JSON.stringify(hidden[0][1]), /"field":"aql_query_expr_\d+"/u);
  }
  await writeFile(join(root, `${name}.json`), query);
}
for (const [name, sql] of [
  ['quoted-column-order', 'SELECT `ID` AS id FROM orders ORDER BY amount'],
  ['hidden-expression-order', 'SELECT id FROM orders ORDER BY amount + 1'],
  ['distinct-selected-order',
    'SELECT DISTINCT amount AS x FROM orders ORDER BY amount'],
  ['selected-expression-order',
    'SELECT amount + 1 AS x FROM orders ORDER BY amount + 1'],
  ['failing-hidden-order',
    'SELECT id FROM orders ORDER BY 1 / (amount - 30)'],
]) {
  const query = queryFrontend.compileValuesQueryJson(sql, 'orders', 'orders',
    JSON.stringify(pairValues), JSON.stringify(Object.keys(pairSchema)),
    `fixture.${name}`);
  assert.notEqual(query, '', name);
  const program: DerivedProgram = JSON.parse(query);
  const derivations = program.stages.flatMap(stage => stage.steps.flatMap(
    step => Object.keys(step.derive ?? {})));
  if (name === 'hidden-expression-order') {
    assert.equal(derivations.filter(field =>
      field.startsWith('aql_query_sort_')).length, 1);
  }
  if (name === 'selected-expression-order') {
    assert.equal(derivations.filter(field =>
      field.startsWith('aql_query_sort_')).length, 0);
    assert.equal(derivations.filter(field =>
      field.startsWith('aql_query_expr_')).length, 1);
  }
  await writeFile(join(root, `${name}.json`), query);
}
const concatQuery = queryFrontend.compileValuesQueryJson(
  "SELECT CONCAT('a', NULL) AS strict, ACTQL.CONCAT('a', NULL) "
    + "AS legacy, CONCAT('é', '😀') AS joined FROM rows",
  'rows', 'rows', JSON.stringify(aliasRows), JSON.stringify(['x', 'y']),
  'fixture.concat_null');
assert.notEqual(concatQuery, '');
await writeFile(join(root, 'concat-query.json'), concatQuery);
const valuesCteQuery = queryFrontend.compileValuesQueryJson(
  'WITH chosen AS (SELECT x, y FROM rows WHERE x > 0) '
    + 'SELECT x FROM chosen',
  'rows', 'rows', JSON.stringify(aliasRows), JSON.stringify(['x', 'y']),
  'fixture.values_cte');
assert.notEqual(valuesCteQuery, '');
await writeFile(join(root, 'values-cte-query.json'), valuesCteQuery);
const peerRows = {values: {schema: {
  id: {type: 'number', nullable: false},
  sort_key: {type: 'number', nullable: false}},
rows: [{id: 3, sort_key: 2}, {id: 1, sort_key: 1},
  {id: 2, sort_key: 1}]}, as: 'rows'};
const peerQuery = queryFrontend.compileValuesQueryJson(
  'SELECT id, RANK() OVER (ORDER BY sort_key) AS ranking, '
    + 'DENSE_RANK() OVER (ORDER BY sort_key) AS dense FROM rows',
  'rows', 'rows', JSON.stringify(peerRows),
  JSON.stringify(['id', 'sort_key']), 'fixture.analytic_peers');
assert.notEqual(peerQuery, '');
await writeFile(join(root, 'analytic-peers.json'), peerQuery);
const joinSubquery = queryFrontend.compileValuesQueryJson(
  'WITH base AS (SELECT id FROM rows) '
    + 'SELECT l.id AS left_id, r.id AS right_id FROM base AS l '
    + 'JOIN (SELECT id FROM base WHERE id > 1) AS r ON l.id = r.id',
  'rows', 'rows', JSON.stringify({...valuesStep, as: 'rows'}),
  JSON.stringify(['id']),
  'fixture.join_subquery');
assert.notEqual(joinSubquery, '');
await writeFile(join(root, 'join-subquery.json'), joinSubquery);
const cteJoinBody = queryFrontend.compileValuesQueryJson(
  'WITH base AS (SELECT id FROM rows), '
    + 'chosen AS (SELECT id FROM base WHERE id > 1), '
    + 'matched AS (SELECT l.id AS id FROM base AS l '
    + 'JOIN chosen AS r ON l.id = r.id) SELECT id FROM matched',
  'rows', 'rows', JSON.stringify({...valuesStep, as: 'rows'}),
  JSON.stringify(['id']), 'fixture.cte_join_body');
assert.notEqual(cteJoinBody, '');
await writeFile(join(root, 'cte-join-body.json'), cteJoinBody);
const computedCteJoinBody = queryFrontend.compileValuesQueryJson(
  'WITH base AS (SELECT id FROM rows), '
    + 'copy AS (SELECT id FROM base), '
    + 'matched AS (SELECT l.id + r.id AS total FROM base AS l '
    + 'JOIN copy AS r ON l.id = r.id WHERE r.id > 1) '
    + 'SELECT total FROM matched',
  'rows', 'rows', JSON.stringify({...valuesStep, as: 'rows'}),
  JSON.stringify(['id']), 'fixture.computed_cte_join_body');
assert.notEqual(computedCteJoinBody, '');
await writeFile(join(root, 'computed-cte-join-body.json'),
  computedCteJoinBody);
const orderedCteJoin = queryFrontend.compileValuesQueryJson(
  'WITH base AS (SELECT id FROM rows), other AS (SELECT id FROM base) '
    + 'SELECT l.id AS x FROM base AS l CROSS JOIN other AS r '
    + 'ORDER BY r.id DESC, x DESC LIMIT 3',
  'rows', 'rows', JSON.stringify({...valuesStep, as: 'rows'}),
  JSON.stringify(['id']), 'fixture.ordered_cte_join');
assert.notEqual(orderedCteJoin, '');
await writeFile(join(root, 'ordered-cte-join.json'), orderedCteJoin);
const setLeft = {values: {schema: {
  a: {type: 'number', nullable: true},
  b: {type: 'string', nullable: false}},
rows: [{a: 1, b: 'x'}, {a: 1, b: 'x'}, {a: 2, b: 'y'},
  {a: null, b: 'n'}]}, as: 'set_left'};
const setRight = {values: {schema: {
  c: {type: 'number', nullable: true},
  d: {type: 'string', nullable: false}},
rows: [{c: 1, d: 'x'}, {c: 3, d: 'z'}, {c: null, d: 'n'}]},
as: 'set_right'};
const collectionQuery = queryFrontend.compileValuesQueryJson(
  "SELECT STRING_AGG(b, '|' ORDER BY a DESC) AS labels FROM set_left",
  'set_left', 'set_left', JSON.stringify(setLeft),
  JSON.stringify(['a', 'b']), 'fixture.collection_query');
assert.notEqual(collectionQuery, '');
await writeFile(join(root, 'collection-query.json'), collectionQuery);
const keyedCollectionRows = {values: {schema: {
  a: {type: 'number', nullable: false}},
rows: [{a: 1}, {a: 1}, {a: 2}]}, as: 'keyed_rows'};
const keyedCollectionQuery = queryFrontend.compileValuesQueryJson(
  'SELECT ARRAY_AGG(DISTINCT a IGNORE NULLS ORDER BY a DESC) AS ids '
    + 'FROM keyed_rows',
  'keyed_rows', 'keyed_rows', JSON.stringify(keyedCollectionRows),
  JSON.stringify(['a']), 'fixture.keyed_collection_query');
assert.notEqual(keyedCollectionQuery, '');
await writeFile(join(root, 'keyed-collection-query.json'),
  keyedCollectionQuery);
const keyedPipeCollectionQuery = queryFrontend.compileValuesQueryJson(
  'FROM keyed_rows |> AGGREGATE '
    + 'ARRAY_AGG(DISTINCT a IGNORE NULLS ORDER BY a DESC) AS ids',
  'keyed_rows', 'keyed_rows', JSON.stringify(keyedCollectionRows),
  JSON.stringify(['a']), 'fixture.keyed_pipe_collection_query');
assert.notEqual(keyedPipeCollectionQuery, '');
await writeFile(join(root, 'keyed-pipe-collection-query.json'),
  keyedPipeCollectionQuery);
const filteredSubqueryJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM (SELECT a, b FROM set_left) AS l |> WHERE l.a > 1 '
    + '|> LEFT JOIN (SELECT c, d FROM set_right) AS r ON l.a = r.c '
    + '|> SELECT l.a AS a, r.d AS d',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.filtered_subquery_join');
assert.notEqual(filteredSubqueryJoin, '');
await writeFile(join(root, 'filtered-subquery-join.json'),
  filteredSubqueryJoin);
const setQuery = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT a, b FROM set_left UNION ALL SELECT c, d FROM set_right',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.set_query');
assert.notEqual(setQuery, '');
await writeFile(join(root, 'set-query.json'), setQuery);
const pipeUnionQuery = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left |> SELECT a, b |> UNION ALL '
    + '(SELECT c, d FROM set_right)',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.set_query');
assert.deepEqual(JSON.parse(pipeUnionQuery), JSON.parse(setQuery));
await writeFile(join(root, 'pipe-union-query.json'), pipeUnionQuery);
const chainedSetSql = 'SELECT a, b FROM set_left UNION ALL '
  + 'SELECT c, d FROM set_right UNION ALL SELECT a, b FROM set_left '
  + 'ORDER BY a DESC LIMIT 4';
const chainedSetPipe = 'FROM set_left |> SELECT a, b |> UNION ALL '
  + '(SELECT c, d FROM set_right) |> UNION ALL '
  + '(SELECT a, b FROM set_left) |> ORDER BY a DESC |> LIMIT 4';
for (const [name, source] of [
  ['chained-set-sql', chainedSetSql],
  ['chained-set-pipe', chainedSetPipe],
]) {
  const query = queryFrontend.compileTwoValuesSetQueryJson(source,
    'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
    'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
    'fixture.chained_set');
  assert.notEqual(query, '', name);
  await writeFile(join(root, name + '.json'), query);
}
assert.deepEqual(
  JSON.parse(await readFile(join(root, 'chained-set-sql.json'), 'utf8')),
  JSON.parse(await readFile(join(root, 'chained-set-pipe.json'), 'utf8')));
const setQueries = [
  ['union-distinct', 'UNION DISTINCT', 'SELECT c, d'],
  ['union-by-name', 'UNION DISTINCT BY NAME', 'SELECT d AS b, c AS a'],
  ['intersect-distinct', 'INTERSECT DISTINCT', 'SELECT c, d'],
  ['except-distinct', 'EXCEPT DISTINCT', 'SELECT c, d'],
];
for (const [name, operator, right] of setQueries) {
  const query = queryFrontend.compileTwoValuesSetQueryJson(
    `SELECT a, b FROM set_left ${operator} ${right} FROM set_right`,
    'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
    'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
    `fixture.${name}`);
  assert.notEqual(query, '', name);
  await writeFile(join(root, `${name}.json`), query);
}
const joinCases: [kind: string, expected: {a: number | null; d: string | null}[]][] = [
  ['inner', [{a: 1, d: 'x'}, {a: 1, d: 'x'}]],
  ['left', [{a: 1, d: 'x'}, {a: 1, d: 'x'},
    {a: 2, d: null}, {a: null, d: null}]],
  ['cross', [
    {a: 1, d: 'x'}, {a: 1, d: 'z'}, {a: 1, d: 'n'},
    {a: 1, d: 'x'}, {a: 1, d: 'z'}, {a: 1, d: 'n'},
    {a: 2, d: 'x'}, {a: 2, d: 'z'}, {a: 2, d: 'n'},
    {a: null, d: 'x'}, {a: null, d: 'z'}, {a: null, d: 'n'},
  ]],
];
for (const [kind] of joinCases) {
  const clause = kind === 'cross'
    ? 'CROSS JOIN set_right AS r'
    : `${kind.toUpperCase()} JOIN set_right AS r ON l.a = r.c`;
  const query = queryFrontend.compileTwoValuesSetQueryJson(
    `SELECT l.a AS a, r.d AS d FROM set_left AS l ${clause}`,
    'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
    'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
    `fixture.join_${kind}`);
  assert.notEqual(query, '', kind);
  await writeFile(join(root, `join-${kind}.json`), query);
}
const pipeJoinQuery = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left AS l |> INNER JOIN set_right AS r ON l.a = r.c '
    + '|> SELECT l.a AS a, r.d AS d',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_inner');
assert.deepEqual(JSON.parse(pipeJoinQuery),
  JSON.parse(await readFile(join(root, 'join-inner.json'), 'utf8')));
await writeFile(join(root, 'join-pipe.json'), pipeJoinQuery);
await writeFile(join(root, 'join-cases.json'), JSON.stringify(joinCases));
const orderedJoinSql = 'SELECT l.a AS a, r.d AS d FROM set_left AS l '
  + 'LEFT JOIN set_right AS r ON l.a = r.c ORDER BY a DESC, d ASC LIMIT 2';
const orderedJoin = queryFrontend.compileTwoValuesSetQueryJson(
  orderedJoinSql,
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_ordered');
assert.notEqual(orderedJoin, '');
await writeFile(join(root, 'join-ordered.json'), orderedJoin);
const hiddenOrderedJoinSql = 'SELECT l.a AS x FROM set_left AS l '
  + 'CROSS JOIN set_right AS r ORDER BY r.d DESC, x DESC LIMIT 3';
const hiddenOrderedJoin = queryFrontend.compileTwoValuesSetQueryJson(
  hiddenOrderedJoinSql,
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_hidden_order');
assert.notEqual(hiddenOrderedJoin, '');
const hiddenOrderedPipe = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left AS l |> CROSS JOIN set_right AS r |> SELECT l.a AS x '
    + '|> ORDER BY r.d DESC, x DESC |> LIMIT 3',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_hidden_order');
assert.deepEqual(JSON.parse(hiddenOrderedPipe),
  JSON.parse(hiddenOrderedJoin));
await writeFile(join(root, 'join-hidden-order.json'), hiddenOrderedJoin);
const collisionOrderedJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT l.a AS d FROM set_left AS l CROSS JOIN set_right AS r '
    + 'ORDER BY d DESC LIMIT 1',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_alias_priority');
assert.notEqual(collisionOrderedJoin, '');
await writeFile(join(root, 'join-alias-priority.json'), collisionOrderedJoin);
const computedJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT l.a + r.c AS total, r.d AS label FROM set_left AS l '
    + 'JOIN set_right AS r ON l.a = r.c',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_computed');
assert.notEqual(computedJoin, '');
const computedPipeJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left AS l |> JOIN set_right AS r ON l.a = r.c '
    + '|> SELECT l.a + r.c AS total, r.d AS label',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_computed');
assert.deepEqual(JSON.parse(computedPipeJoin), JSON.parse(computedJoin));
await writeFile(join(root, 'join-computed.json'), computedJoin);
const distinctJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT DISTINCT l.a AS a FROM set_left AS l '
    + 'JOIN set_right AS r ON l.a = r.c',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_distinct');
assert.notEqual(distinctJoin, '');
await writeFile(join(root, 'join-distinct.json'), distinctJoin);
const computedLeftJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT l.a + r.c AS total, r.d AS label FROM set_left AS l '
    + 'LEFT JOIN set_right AS r ON l.a = r.c',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_computed_left');
assert.notEqual(computedLeftJoin, '');
await writeFile(join(root, 'join-computed-left.json'), computedLeftJoin);
const filteredLeftJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'SELECT l.a AS a FROM set_left AS l LEFT JOIN set_right AS r '
    + 'ON l.a = r.c WHERE r.c IS NULL',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_filtered_left');
assert.notEqual(filteredLeftJoin, '');
const filteredPipeJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left AS l |> LEFT JOIN set_right AS r ON l.a = r.c '
    + '|> WHERE r.c IS NULL |> SELECT l.a AS a',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_filtered_left');
assert.deepEqual(JSON.parse(filteredPipeJoin), JSON.parse(filteredLeftJoin));
await writeFile(join(root, 'join-filtered-left.json'), filteredLeftJoin);
const prefilteredPipeJoin = queryFrontend.compileTwoValuesSetQueryJson(
  'FROM set_left AS l |> WHERE l.a > 1 '
    + '|> LEFT JOIN set_right AS r ON l.a = r.c '
    + '|> SELECT l.a AS a, r.d AS d',
  'set_left', JSON.stringify(setLeft), JSON.stringify(['a', 'b']),
  'set_right', JSON.stringify(setRight), JSON.stringify(['c', 'd']),
  'fixture.join_prefiltered_left');
assert.notEqual(prefilteredPipeJoin, '');
await writeFile(join(root, 'join-prefiltered-left.json'),
  prefilteredPipeJoin);
const demandLeft = {values: {schema: {
  a: {type: 'number', nullable: false}},
rows: [{a: 0}, {a: 1}]}, as: 'set_left'};
const demandRight = {values: {schema: {
  c: {type: 'number', nullable: false}},
rows: [{c: 0}, {c: 1}]}, as: 'set_right'};
const eagerAndQuery = queryFrontend.compileValuesQueryJson(
  'SELECT a FROM set_left WHERE a <> 0 AND 10 / a > 1',
  'set_left', 'set_left', JSON.stringify(demandLeft),
  JSON.stringify(['a']), 'fixture.eager_and_failure');
assert.notEqual(eagerAndQuery, '');
await writeFile(join(root, 'eager-and-query.json'), eagerAndQuery);
for (const [name, sql] of [
  ['filtered-demand', 'SELECT 10 / l.a AS ratio FROM set_left AS l '
    + 'JOIN set_right AS r ON l.a = r.c WHERE l.a <> 0'],
  ['case-demand', 'SELECT CASE WHEN l.a = 0 THEN 0 ELSE 10 / l.a END '
    + 'AS ratio FROM set_left AS l JOIN set_right AS r ON l.a = r.c'],
]) {
  const query = queryFrontend.compileTwoValuesSetQueryJson(sql,
    'set_left', JSON.stringify(demandLeft), JSON.stringify(['a']),
    'set_right', JSON.stringify(demandRight), JSON.stringify(['c']),
    `fixture.join_${name}`);
  assert.notEqual(query, '', name);
  await writeFile(join(root, `join-${name}.json`), query);
}
const sourceCatalog = await readFile(join(repository,
  'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
const catalog = sourceCatalog.slice(sourceCatalog.indexOf(
  'fn query_amount_nullable_catalog')).match(
  /query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")\s*,\s*expected="([^"]+)"/u);
assert.ok(catalog);
const sourceEnvironment: SourceFixtureEnvironment = JSON.parse(JSON.parse(catalog[1]));
const sourceSelector = {source_ref: 'connector://crm/main/r#v',
  source_contract_cid:
    'sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3',
  source_view_contract_cid:
    'sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3',
  read_mode: 'snapshot'};
const schemaSnapshot = {...sourceSelector,
  output_carrier: 'relation',
  carrier_schema_contract_cid:
    'sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4',
  source_data_policy_cid:
    'sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf',
  data_classification: 'unknown'};
sourceEnvironment.schema_snapshots = [schemaSnapshot];
sourceEnvironment.connector_capabilities = [{...sourceSelector,
  capability_contract_cids: [
    'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3'],
}];
Object.assign(sourceEnvironment.host_policy_profile.capacity, {
  max_analytic_frame_memberships: 10000,
  max_analytic_input_wire_bytes: 10000,
  max_analytic_output_wire_bytes: 10000,
  max_analytic_partition_wire_bytes: 10000,
});
// The fixture's existing capacity is an explicit operator selection. Preserve
// the remaining policy fields from this same installed Host base publication.
const sourceBaseEnvironment: Pick<SourceFixtureEnvironment, 'host_policy_profile'> = JSON.parse(await readFile(join(root, 'node_modules',
  '@actql', 'local-node', 'spec', 'local-check-environment.json'), 'utf8'));
const hostCapacityPolicy = sourceEnvironment.host_policy_profile.capacity;
sourceEnvironment.host_policy_profile = {...sourceBaseEnvironment.host_policy_profile,
  capacity: hostCapacityPolicy};
const {evidence_bundle_cid: _originalEvidence, ...sourceEnvironmentBody} = sourceEnvironment;
sourceEnvironment.evidence_bundle_cid = machineCid(sourceEnvironmentBody);
const compileCapturedQuery = (...args: QueryInputs) => queryFrontend.compileCapturedQueryJson(
  ...args, canonicalText(sourceEnvironment), sourceEnvironment.evidence_bundle_cid!);
const capturedQuery = compileCapturedQuery(
  'SELECT id FROM records WHERE id > 1', 'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_query');
assert.notEqual(capturedQuery, '');
await writeFile(join(root, 'captured-query.json'), capturedQuery);
const capturedCteQuery = compileCapturedQuery(
  'WITH chosen AS (SELECT id, amount FROM records WHERE id > 1) '
    + 'SELECT id FROM chosen',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_cte');
assert.notEqual(capturedCteQuery, '');
await writeFile(join(root, 'captured-cte-query.json'), capturedCteQuery);
const capturedSubquery = compileCapturedQuery(
  'SELECT outer_rows.id FROM '
    + '(SELECT DISTINCT inner_rows.id FROM '
    + '(SELECT id FROM records WHERE id > 1) AS inner_rows '
    + 'ORDER BY id LIMIT 2) AS outer_rows',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_subquery');
assert.notEqual(capturedSubquery, '');
await writeFile(join(root, 'captured-subquery.json'), capturedSubquery);
const reusedCteQuery = compileCapturedQuery(
  'WITH chosen AS (SELECT id, amount FROM records WHERE id > 1) '
    + 'SELECT l.id AS left_id, r.id AS right_id '
    + 'FROM chosen AS l JOIN chosen AS r ON l.id = r.id',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.reused_cte');
assert.notEqual(reusedCteQuery, '');
await writeFile(join(root, 'reused-cte-query.json'), reusedCteQuery);
const usingCteQuery = compileCapturedQuery(
  'WITH chosen AS (SELECT id, amount FROM records WHERE id > 1) '
    + 'SELECT id FROM chosen AS l JOIN chosen AS r USING (id)',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.using_cte');
assert.notEqual(usingCteQuery, '');
await writeFile(join(root, 'using-cte-query.json'), usingCteQuery);
const fullUsingCteQuery = compileCapturedQuery(
  'WITH acquired AS (SELECT id FROM records WHERE id > 1), '
    + 'chosen AS (SELECT DISTINCT id FROM acquired), '
    + 'left_part AS (SELECT id FROM chosen WHERE id = 2), '
    + 'right_part AS (SELECT id FROM chosen WHERE id = 3) '
    + 'SELECT id, l.id AS left_id, r.id AS right_id '
    + 'FROM left_part AS l FULL JOIN right_part AS r USING (id)',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.full_using_cte');
assert.notEqual(fullUsingCteQuery, '');
await writeFile(join(root, 'full-using-cte-query.json'), fullUsingCteQuery);
const chainedCteQuery = compileCapturedQuery(
  'WITH first AS (SELECT id, amount FROM records WHERE id > 1), '
    + 'second AS (SELECT id FROM first WHERE amount >= 20) '
    + 'SELECT id FROM second',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.chained_cte');
assert.notEqual(chainedCteQuery, '');
await writeFile(join(root, 'chained-cte-query.json'), chainedCteQuery);
const capturedCteJoinBody = compileCapturedQuery(
  'WITH acquired AS (SELECT id, amount FROM records WHERE id > 1), '
    + 'chosen AS (SELECT id FROM acquired WHERE id = 3), '
    + 'matched AS (SELECT l.id AS id, l.amount AS amount '
    + 'FROM acquired AS l JOIN chosen AS r ON l.id = r.id) '
    + 'SELECT id, amount FROM matched',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_cte_join_body');
assert.notEqual(capturedCteJoinBody, '');
await writeFile(join(root, 'captured-cte-join-body.json'),
  capturedCteJoinBody);
const capturedComputedCteJoinBody = compileCapturedQuery(
  'WITH acquired AS (SELECT id FROM records WHERE id > 1), '
    + 'copy AS (SELECT id FROM acquired), '
    + 'matched AS (SELECT l.id + r.id AS total FROM acquired AS l '
    + 'JOIN copy AS r ON l.id = r.id WHERE r.id > 2) '
    + 'SELECT total FROM matched',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_computed_cte_join_body');
assert.notEqual(capturedComputedCteJoinBody, '');
await writeFile(join(root, 'captured-computed-cte-join-body.json'),
  capturedComputedCteJoinBody);
const capturedSetQuery = compileCapturedQuery(
  'SELECT id FROM records WHERE id > 1 UNION ALL '
    + 'SELECT id FROM records WHERE id > 1',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_set_query');
assert.notEqual(capturedSetQuery, '');
await writeFile(join(root, 'captured-set-query.json'), capturedSetQuery);
const capturedPipeSetQuery = compileCapturedQuery(
  'FROM records |> WHERE id > 1 |> SELECT id |> UNION ALL '
    + '(SELECT id FROM records WHERE id > 1)',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.captured_set_query');
assert.deepEqual(JSON.parse(capturedPipeSetQuery),
  JSON.parse(capturedSetQuery));
await writeFile(join(root, 'captured-pipe-set-query.json'),
  capturedPipeSetQuery);
for (const [name, sql] of [
  ['captured-union-by-name',
    'SELECT id AS key, amount AS value FROM records WHERE id > 1 '
      + 'UNION DISTINCT BY NAME SELECT amount AS value, id AS key '
      + 'FROM records WHERE id > 1'],
  ['captured-intersect',
    'SELECT id FROM records WHERE id > 1 INTERSECT DISTINCT '
      + 'SELECT id FROM records WHERE id > 1'],
  ['captured-except',
    'SELECT id FROM records WHERE id > 1 EXCEPT DISTINCT '
      + 'SELECT id FROM records WHERE id > 1'],
]) {
  const program = compileCapturedQuery(sql,
    'records', 'remote',
    JSON.stringify({connector: 'crm/main', resource: 'r'}),
    JSON.stringify(['id', 'amount']), 'fixture.' + name);
  assert.notEqual(program, '', name);
  await writeFile(join(root, name + '.json'), program);
}
const distinctQuery = compileCapturedQuery(
  'SELECT DISTINCT id FROM records WHERE id > 1 ORDER BY id',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.distinct_query');
assert.notEqual(distinctQuery, '');
await writeFile(join(root, 'distinct-query.json'), distinctQuery);
const distinctExpressionQuery = compileCapturedQuery(
  'SELECT DISTINCT id + 1 AS next FROM records WHERE id > 0 '
    + 'ORDER BY id + 1',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.distinct_expression');
assert.notEqual(distinctExpressionQuery, '');
await writeFile(join(root, 'distinct-expression-query.json'),
  distinctExpressionQuery);
const groupedQuery = compileCapturedQuery(
  'SELECT id, COUNT(*) AS n FROM records WHERE id > 0 GROUP BY id HAVING n > 1 ORDER BY id',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.grouped_query');
assert.notEqual(groupedQuery, '');
const pipeGroupedQuery = compileCapturedQuery(
  'FROM records |> WHERE id > 0 |> AGGREGATE COUNT(*) AS n GROUP BY id |> WHERE n > 1 |> SELECT id, n |> ORDER BY id',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.grouped_query');
assert.deepEqual(JSON.parse(groupedQuery), groupedQueryCases[0].expected);
assert.deepEqual(JSON.parse(pipeGroupedQuery), groupedQueryCases[1].expected);
await writeFile(join(root, 'grouped-query.json'), groupedQuery);
const aliasGroupedQuery = compileCapturedQuery(
  'SELECT amount AS id, COUNT(*) AS n FROM records WHERE id > 0 '
    + 'GROUP BY id HAVING n > 1',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.alias_grouped_query');
assert.notEqual(aliasGroupedQuery, '');
await writeFile(join(root, 'alias-grouped-query.json'), aliasGroupedQuery);
const computedGroupedQuery = compileCapturedQuery(
  'SELECT amount + 1 AS bucket, COUNT(*) AS n '
    + 'FROM records WHERE id > 0 GROUP BY bucket',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.computed_grouped_query');
assert.notEqual(computedGroupedQuery, '');
await writeFile(join(root, 'computed-grouped-query.json'),
  computedGroupedQuery);
const analyticQuery = compileCapturedQuery(
  'SELECT id, RANK() OVER (ORDER BY id) AS ranking FROM records WHERE id > 0',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.analytic_query');
assert.notEqual(analyticQuery, '');
await writeFile(join(root, 'analytic-query.json'), analyticQuery);
const analyticCases: [name: string, sql: string, expected: Record<string, number | null>[]][] = [
  ['row-number',
    'SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS pos '
      + 'FROM records WHERE id < 3',
    [{id: 1, pos: 1}, {id: 2, pos: 2}]],
  ['lag',
    'SELECT id, LAG(id) OVER (ORDER BY id) AS previous '
      + 'FROM records WHERE id < 3',
    [{id: 1, previous: null}, {id: 2, previous: 1}]],
  ['dense-rank',
    'SELECT id, DENSE_RANK() OVER (ORDER BY id) AS ranking '
      + 'FROM records WHERE id < 3',
    [{id: 1, ranking: 1}, {id: 2, ranking: 2}]],
  ['lead', quotedLeadQuery,
    [{id: 1, following: 2}, {id: 2, following: null}]],
  ['first-value',
    'SELECT id, FIRST_VALUE(amount) OVER (ORDER BY id '
      + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS first_amount '
      + 'FROM records WHERE id < 3',
    [{id: 1, first_amount: null}, {id: 2, first_amount: null}]],
  ['last-value',
    'SELECT id, LAST_VALUE(amount) OVER (ORDER BY id '
      + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_amount '
      + 'FROM records WHERE id < 3',
    [{id: 1, last_amount: null}, {id: 2, last_amount: 20}]],
  ['frame-count',
    'SELECT id, COUNT(id) OVER (ORDER BY id '
      + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running '
      + 'FROM records WHERE id < 3',
    [{id: 1, running: 1}, {id: 2, running: 2}]],
  ['frame-min-max',
    'SELECT id, MIN(amount) OVER (ORDER BY id '
      + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS lo, '
      + 'MAX(amount) OVER (ORDER BY id '
      + 'ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS hi '
      + 'FROM records WHERE id > 0',
    [{id: 3, lo: 20, hi: 30}, {id: 1, lo: null, hi: null},
      {id: 2, lo: 20, hi: 20}, {id: 3, lo: 20, hi: 30}]],
  ['over-alias-scope',
    'SELECT amount AS id, ROW_NUMBER() OVER (ORDER BY id) AS pos '
      + 'FROM records WHERE id < 3 ORDER BY id DESC',
    [{id: 20, pos: 2}, {id: null, pos: 1}]],
  ['pipe-extend-over',
    'FROM records |> WHERE id < 3 '
      + '|> EXTEND amount + 1 AS adjusted '
      + '|> SELECT id, adjusted, ROW_NUMBER() OVER (ORDER BY id) AS pos',
    [{id: 1, adjusted: null, pos: 1},
      {id: 2, adjusted: 21, pos: 2}]],
  ['pipe-set-over-snapshot',
    'FROM records AS before |> WHERE id < 3 |> SET id = amount '
      + '|> SELECT before.id AS old_id, id, '
      + 'ROW_NUMBER() OVER (ORDER BY before.id) AS pos',
    [{old_id: 1, id: null, pos: 1},
      {old_id: 2, id: 20, pos: 2}]],
];
for (const [name, sql] of analyticCases) {
  const query = compileCapturedQuery(sql,
    'records', 'remote',
    JSON.stringify({connector: 'crm/main', resource: 'r'}),
    JSON.stringify(['id', 'amount']), `fixture.analytic_${name}`);
  assert.notEqual(query, '', name);
  await writeFile(join(root, `analytic-${name}.json`), query);
}
const pipeRowNumber = compileCapturedQuery(
  'FROM records |> WHERE id < 3 '
    + '|> SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS pos',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.analytic_row-number');
assert.deepEqual(JSON.parse(pipeRowNumber),
  JSON.parse(await readFile(join(root, 'analytic-row-number.json'), 'utf8')));
await writeFile(join(root, 'analytic-pipe-row-number.json'), pipeRowNumber);
analyticCases.push(['pipe-row-number', '', [{id: 1, pos: 1}, {id: 2, pos: 2}]]);
await writeFile(join(root, 'analytic-cases.json'),
  JSON.stringify(analyticCases.map(([name, , expected]) => [name, expected])));
const extendedQuery = compileCapturedQuery(
  'FROM records |> WHERE id > 0 |> EXTEND amount + 1 AS adjusted |> SELECT id, adjusted',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.extended_query');
assert.notEqual(extendedQuery, '');
await writeFile(join(root, 'extended-query.json'), extendedQuery);
const pipeSetQuery = compileCapturedQuery(
  'FROM records AS before |> WHERE id > 0 '
    + '|> SET id = amount, amount = id '
    + '|> SELECT before.id AS old_id, before.amount AS old_amount, id, amount',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.pipe_set_query');
assert.notEqual(pipeSetQuery, '');
await writeFile(join(root, 'pipe-set-query.json'), pipeSetQuery);
const pipeSetGroupedQuery = compileCapturedQuery(
  'FROM records |> WHERE amount > 0 |> SET id = amount '
    + '|> AGGREGATE COUNT(*) AS n GROUP BY id |> SELECT id, n '
    + '|> ORDER BY id',
  'records', 'remote',
  JSON.stringify({connector: 'crm/main', resource: 'r'}),
  JSON.stringify(['id', 'amount']), 'fixture.pipe_set_grouped_query');
assert.notEqual(pipeSetGroupedQuery, '');
await writeFile(join(root, 'pipe-set-grouped-query.json'),
  pipeSetGroupedQuery);
await writeFile(join(root, 'segmented-join-program.json'), await readFile(
  join(repository, 'adapters/host-node/fixtures/segmented-join-program.json')));
await writeFile(join(root, 'segmented-results-program.json'), await readFile(
  join(repository, 'adapters/host-node/fixtures/segmented-results-program.json')));
const databasePath = join(root, 'records.duckdb');
const {DuckDBInstance}: Pick<typeof import('@duckdb/node-api'), 'DuckDBInstance'> = createRequire(join(root, 'node_modules', '@actql',
  'local-node', 'package.json'))('@duckdb/node-api');
const sourceDatabase = await DuckDBInstance.create(databasePath);
const sourceConnection = await sourceDatabase.connect();
try {
  await sourceConnection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
  await sourceConnection.run('INSERT INTO records VALUES (3,30),(1,NULL),'
    + '(2,20),(3,30)');
} finally {
  sourceConnection.closeSync();
  sourceDatabase.closeSync();
}
await writeFile(join(root, 'source-profile.json'), JSON.stringify({checkEnvironmentWire: canonicalText(sourceEnvironment)}));

const exampleSource = join(repository, 'adapters/connectors/duckdb/node/examples');
const example = join(root, 'duckdb-local-host-example');
await mkdir(example);
for (const name of ['local-host-cli.mjs', 'local-host.mjs', 'program.json', 'parameters.json']) {
  await copyFile(join(exampleSource, name), join(example, name));
}
const exampleHost = join(example, 'host');
await adoptDistributionDuckDb({
  directory: exampleHost, sources: [{database: databasePath, schema: 'main', table: 'records',
    sourceRef: sourceSelector.source_ref,
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
  checkedEnvironment: sourceEnvironment, capacity: hostCapacityPolicy,
  resultNames: ['b', 'c'], environment,
});
const exampleOptions = join(example, 'open-options.json');
const adoptedExample: OpenOptions = {stateDir: exampleHost, durability: 'durable'};
await writeFile(exampleOptions, JSON.stringify(adoptedExample));
const exampleOutput = JSON.parse(run('node', [join(example, 'local-host-cli.mjs'),
  exampleOptions], example)) as {
    ref: {runDefinitionCid: string};
    status: string;
    results: {b: {id: number}[]; c: {id: number}[]};
  };
assert.equal(exampleOutput.status, 'succeeded');
assert.match(exampleOutput.ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
assert.deepEqual(exampleOutput.results.b.map(row => row.id).sort((a, b) => a - b), [2, 3, 3]);
assert.deepEqual(exampleOutput.results.c, [{id: 3}, {id: 3}]);
console.log('Packed DuckDB Local Host example publishes both Results through the public client');

if (!projectionOnly) {
  const directory = join(root, 'acquired-lost-ack-state');
  await adoptDistributionDuckDb({
    directory, sources: [{database: databasePath, schema: 'main', table: 'records',
      sourceRef: sourceSelector.source_ref,
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
    checkedEnvironment: sourceEnvironment, capacity: hostCapacityPolicy,
    resultNames: ['b', 'c'], standardResultStore: true, configuredHttps: true, environment,
  });
  await writeFile(join(root, 'adopted-acquired-lost-ack.mjs'), `
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {resolve} from 'node:path';
import {connect} from '@actql/node';
import {DuckDBInstance} from '@duckdb/node-api';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {getSubmissionInput} from '@actql/sdk';

export async function verifyAcquiredLostAck(acquiredDocument, expectedRows) {
  const directory = resolve('acquired-lost-ack-state');
  const account = await readFile(resolve(directory, 'source', 'account.json'));
  const tls = {key: await readFile('remote.key'), cert: await readFile('remote.crt')};
  const physicalDatabase = resolve(directory, 'records.duckdb');
  const entered = Promise.withResolvers();
  const release = Promise.withResolvers();
  const reserved = Promise.withResolvers();
  const originalCreate = DuckDBInstance.create;
  const originalFetch = globalThis.fetch;
  const signal = AbortSignal.timeout(15_000);
  let sourceOpens = 0;
  let host, server, client, checkedFailure;
  try {
    host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer packed-test-token' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
        currentAccount: principal => principal === 'operator' ? account : undefined,
        observe(name, detail) {
          if (name === 'physical_start_reserved') reserved.resolve(detail.ref);
        }},
    });
    server = createServer(tls, host.handler);
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const address = server.address();
    assert(address && typeof address === 'object');
    const endpoint = 'https://127.0.0.1:' + address.port;
    client = await connect({mode: 'remote', endpoint, token: 'packed-test-token',
      durability: 'durable'});

    // Hold the exact acquired database at its original provider entry.
    // The real submit response must follow release of this physical open.
    DuckDBInstance.create = async function(path, options) {
      if (path === physicalDatabase) {
        sourceOpens++;
        entered.resolve();
        await release.promise;
      }
      return originalCreate.call(this, path, options);
    };
    let acquiredReplyLost = false;
    let acquiredLostSubmissionRef;
    globalThis.fetch = async (url, options) => {
      const reply = await originalFetch(url, options);
      const request = new URL(url);
      if (!acquiredReplyLost && request.origin === endpoint &&
          request.pathname === '/actql/client/0.1/submit-named-intent') {
        await reply.arrayBuffer();
        acquiredReplyLost = true;
        throw new Error('AcquiredAcceptanceReplyLost');
      }
      return reply;
    };
    checkedFailure = assert.rejects(client.startSource(acquiredDocument,
      {format: 'json', requestId: 'packed-acquired-lost-ack',
        parameters: {minimum: 1}, signal}), error => {
      assert.equal(error.code, 'SubmissionUnknown');
      assert.equal(error.requestId, 'packed-acquired-lost-ack');
      assert.equal(error.cause?.message, 'AcquiredAcceptanceReplyLost');
      acquiredLostSubmissionRef = getSubmissionInput(error).submissionRef;
      assert(acquiredLostSubmissionRef);
      return true;
    });
    const [reservedRef] = await Promise.race([
      Promise.all([reserved.promise, entered.promise]),
      checkedFailure.then(() => assert.fail('Named submit replied before its Source was released')),
    ]);
    assert.equal(sourceOpens, 1);
    assert.equal(acquiredReplyLost, false);
    release.resolve();
    await checkedFailure;
    globalThis.fetch = originalFetch;
    assert.equal(acquiredReplyLost, true);
    const foundAcquired = await client.lookupSubmission(acquiredLostSubmissionRef, {signal});
    assert.equal(foundAcquired.kind, 'ready');
    assert.deepEqual(foundAcquired.submissionRef, acquiredLostSubmissionRef);
    const recoveredAcquired = await client.attach(foundAcquired.admission.ref, {signal});
    assert.deepEqual(recoveredAcquired.ref, foundAcquired.admission.ref);
    assert.deepEqual(recoveredAcquired.ref, reservedRef);
    assert.equal((await recoveredAcquired.wait({signal})).status, 'succeeded');
    assert.deepEqual(await recoveredAcquired.result('b').all({signal}), expectedRows);
    assert.equal(sourceOpens, 1, 'recovery did not reopen the physical Source');
    console.log('Adopted DuckDB Host recovered the original after its submit reply was lost');
  } finally {
    release.resolve();
    await checkedFailure?.catch(() => {});
    globalThis.fetch = originalFetch;
    DuckDBInstance.create = originalCreate;
    try { await client?.close(); }
    finally {
      try {
        if (server?.listening) {
          server.closeAllConnections();
          await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
        }
      } finally {
        if (host) assert.deepEqual(await host.close(), {pending: false});
      }
    }
  }
}
`);
}

await writeFile(join(root, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {connect} from '@actql/node';
import {connectInProcess} from '@actql/sdk/host-port';
import {getSubmissionAttempt, getSubmissionInput, getSubmissionOutcome} from '@actql/sdk';
import {checkCurrentGraph} from './node-client-graph-smoke.mjs';

// Count actual prepared statements against the physical source. Both the
// single-use and reused-CTE Programs use the same checked acquisition.
const {DuckDBConnection} = createRequire(import.meta.url)('@duckdb/node-api');
const originalExtractStatements = DuckDBConnection.prototype.extractStatements;
const physicalSourceStatements = [];
DuckDBConnection.prototype.extractStatements = function(sql) {
  if (sql.toLowerCase().includes('records')) {
    physicalSourceStatements.push(sql);
  }
  return originalExtractStatements.call(this, sql);
};

const calls = [];
const originalFetch = globalThis.fetch;
globalThis.fetch = async (_url, init) => {
  const body = JSON.parse(init.body);
  calls.push(body.connection);
  return Response.json({version: 'actql-client-host/0.1',
    mode: body.connection.mode, owner: body.connection.owner,
    durability: 'volatile', scopeRef: 'scope-a', capabilities: [],
    limits: {maxReadWireBytes: 1024, maxRowWireBytes: 512,
      maxRowRetainedValueBytes: 512, maxRetainedValueBytes: 1024,
      maxRows: 10, maxBatchRows: 10,
      maxBatchRetainedValueBytes: 1024}});
};
const connected = [
  {mode: 'remote', endpoint: 'https://remote.example/', token: 'token'},
  {mode: 'local', owner: 'local', endpoint: 'https://local.example/',
    token: 'token'},
  {mode: 'hybrid', owner: 'cloud', endpoint: 'https://cloud.example/',
    token: 'token', runners: ['runner-a'], movementPolicyRef: 'movement-a'},
  {mode: 'hybrid', owner: 'local', endpoint: 'https://local.example/',
    token: 'token', cloudConnectionRef: 'registered-cloud-a',
    movementPolicyRef: 'movement-a'},
];
for (const selected of connected) {
  const client = await connect(selected);
  assert.equal(client.profile.mode, selected.mode);
  assert.equal(client.profile.owner, selected.owner ?? 'remote');
  client.close();
}
const document = readFileSync('values.json', 'utf8');
const valuesQueryDocument = readFileSync('query-values.json', 'utf8');
const nestedQueryDocument = readFileSync('query-nested-values.json', 'utf8');
const expectedNestedRows = [{id: 1, items: [2, null], v: [1, 2]},
  {id: 2, items: [], v: [3, 4]}];
const computedValuesQueryDocument = readFileSync('query-computed-values.json',
  'utf8');
const pairQueryDocument = readFileSync('query-pair.json', 'utf8');
const pairExpectedRows = JSON.parse(readFileSync(
  'query-pair.expected-rows.json', 'utf8'));
async function checkQueryPair(client, suffix) {
  const execution = await client.startSource(pairQueryDocument,
    {format: 'json', requestId: 'packed-query-pair-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(), pairExpectedRows);
}
const fullUsingValuesDocument = readFileSync('query-full-using-values.json',
  'utf8');
async function checkOrderScopes(client, suffix) {
  for (const [name, expected] of [
    ['plain-select-where', [{x: 1}, {x: 2}]],
    ['set-select-where', [{x: 1}, {x: 2}]],
    ['set-select-extend', [{z: 2}, {z: 3}]],
    ['equal-selected-expressions', [{a: 2, b: 2}, {a: 3, b: 3}]],
    ['distinct-equal-selected-expressions', [{a: 2, b: 2}, {a: 3, b: 3}]],
  ]) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(), expected);
  }

  for (const [name, expected] of [
    ['alias-order', [{y: 1}, {y: 2}]],
    ['hidden-order', [{x: 2}, {x: 1}]],
    ['alias-expression-order', [{y: 1}, {y: 2}]],
    ['computed-alias-expression-order', [{z: 2}, {z: 3}]],
    ['qualified-input-expression-order', [{y: 2}, {y: 1}]],
    ['quoted-column-order', [{id: 'o2'}, {id: 'o3'}, {id: 'o1'}]],
    ['hidden-expression-order', [{id: 'o2'}, {id: 'o3'}, {id: 'o1'}]],
    ['distinct-selected-order', [{x: 30}, {x: 80}, {x: 120}]],
    ['selected-expression-order', [{x: 31}, {x: 81}, {x: 121}]],
  ]) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
  const failed = await client.startSource(
    readFileSync('failing-hidden-order.json', 'utf8'),
    {format: 'json', requestId: 'packed-failing-hidden-order-' + suffix});
  const state = await failed.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  await assert.rejects(failed.result('answer').all());
}
async function checkConcat(client, suffix) {
  const execution = await client.startSource(
    readFileSync('concat-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-concat-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(), [
    {strict: null, legacy: 'a', joined: 'é😀'},
    {strict: null, legacy: 'a', joined: 'é😀'},
  ]);
}
async function checkValuesCte(client, suffix) {
  const execution = await client.startSource(
    readFileSync('values-cte-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-values-cte-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{x: 2}, {x: 1}]);
}
async function checkPipeSnapshots(client, suffix) {
  for (const [name, expected] of [
    ['pipe-swap', [{old_x: 2, old_y: 1, x: 1, y: 2},
      {old_x: 1, old_y: 2, x: 2, y: 1}]],
    ['pipe-drop-old', [{old_x: 2, y: 1}, {old_x: 1, y: 2}]],
  ]) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
}
async function checkNullOrder(client, suffix) {
  for (const [name, expected] of [
    ['null-order-asc', [{a: null}, {a: 1}, {a: 2}]],
    ['null-order-desc', [{a: 2}, {a: 1}, {a: null}]],
  ]) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
  const paged = await client.startSource(readFileSync('paged-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-paged-query-' + suffix});
  assert.equal((await paged.wait()).status, 'succeeded');
  assert.deepEqual(await paged.result('answer').all(), [{a: 1}, {a: 2}]);
}
async function checkGlobalCounts(client, suffix) {
  for (const name of ['count-nullable', 'count-variety', 'count-empty']) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(),
      JSON.parse(readFileSync(name + '-expected.json', 'utf8')));
  }
}
async function checkNumericAggregate(client, suffix) {
  for (const [name, expected] of [
    ['numeric-aggregate', [{total: 5, average: 5 / 3}]],
    ['numeric-aggregate-empty', [{total: null, average: null}]],
    ['numeric-window', [
      {id: 1, total: 1, average: 1},
      {id: 2, total: 1, average: 1},
      {id: 3, total: 3, average: 1.5},
      {id: 4, total: 5, average: 5 / 3},
    ]],
  ]) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
}
async function checkAnalyticPeers(client, suffix) {
  const execution = await client.startSource(
    readFileSync('analytic-peers.json', 'utf8'),
    {format: 'json', requestId: 'packed-analytic-peers-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{id: 3, ranking: 3, dense: 2}, {id: 1, ranking: 1, dense: 1},
      {id: 2, ranking: 1, dense: 1}]);
}
async function checkJoinSubquery(client, suffix) {
  const execution = await client.startSource(
    readFileSync('join-subquery.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-subquery-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{left_id: 2, right_id: 2}]);
}
async function checkCteJoinBody(client, suffix) {
  const execution = await client.startSource(
    readFileSync('cte-join-body.json', 'utf8'),
    {format: 'json', requestId: 'packed-cte-join-body-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(), [{id: 2}]);
  const computed = await client.startSource(
    readFileSync('computed-cte-join-body.json', 'utf8'),
    {format: 'json', requestId: 'packed-computed-cte-join-body-' + suffix});
  assert.equal((await computed.wait()).status, 'succeeded');
  assert.deepEqual(await computed.result('answer').all(), [{total: 4}]);
  const ordered = await client.startSource(
    readFileSync('ordered-cte-join.json', 'utf8'),
    {format: 'json', requestId: 'packed-ordered-cte-join-' + suffix});
  const orderedStatus = await ordered.wait();
  assert.equal(orderedStatus.status, 'succeeded',
    JSON.stringify(orderedStatus));
  assert.deepEqual(await ordered.result('answer').all(),
    [{x: 2}, {x: 1}, {x: 2}]);
}
async function checkFilteredSubqueryJoin(client, suffix) {
  const execution = await client.startSource(
    readFileSync('filtered-subquery-join.json', 'utf8'),
    {format: 'json', requestId: 'packed-filtered-subquery-join-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{a: 2, d: null}]);
}
async function checkFullUsingValues(client, suffix) {
  const execution = await client.startSource(fullUsingValuesDocument,
    {format: 'json', requestId: 'packed-full-using-values-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(sortedRows(await execution.result('answer').all()),
    sortedRows([{id: 1}, {id: 2}]));
}
const setQueryDocument = readFileSync('set-query.json', 'utf8');
const pipeUnionQueryDocument = readFileSync('pipe-union-query.json', 'utf8');
const expectedUnionRows = [{a: 1, b: 'x'}, {a: 1, b: 'x'},
  {a: 2, b: 'y'}, {a: null, b: 'n'}, {a: 1, b: 'x'},
  {a: 3, b: 'z'}, {a: null, b: 'n'}];
const setExpectations = [
  ['union-distinct', [{a: 1, b: 'x'}, {a: 2, b: 'y'},
    {a: null, b: 'n'}, {a: 3, b: 'z'}]],
  ['union-by-name', [{a: 1, b: 'x'}, {a: 2, b: 'y'},
    {a: null, b: 'n'}, {a: 3, b: 'z'}]],
  ['intersect-distinct', [{a: 1, b: 'x'}, {a: null, b: 'n'}]],
  ['except-distinct', [{a: 2, b: 'y'}]],
];
const sortedRows = rows => rows.map(row => JSON.stringify(row)).sort();
async function checkJoinCases(client, suffix) {
  const cases = JSON.parse(readFileSync('join-cases.json', 'utf8'));
  for (const [kind, expected] of cases) {
    const execution = await client.startSource(
      readFileSync('join-' + kind + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-join-' + kind + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(sortedRows(await execution.result('answer').all()),
      sortedRows(expected));
  }
  const execution = await client.startSource(readFileSync('join-pipe.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-pipe-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(sortedRows(await execution.result('answer').all()),
    sortedRows(cases[0][1]));
  const computed = await client.startSource(
    readFileSync('join-computed.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-computed-' + suffix});
  assert.equal((await computed.wait()).status, 'succeeded');
  assert.deepEqual(await computed.result('answer').all(),
    [{total: 2, label: 'x'}, {total: 2, label: 'x'}]);
  const distinct = await client.startSource(
    readFileSync('join-distinct.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-distinct-' + suffix});
  assert.equal((await distinct.wait()).status, 'succeeded');
  assert.deepEqual(await distinct.result('answer').all(), [{a: 1}]);
  const computedLeft = await client.startSource(
    readFileSync('join-computed-left.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-computed-left-' + suffix});
  assert.equal((await computedLeft.wait()).status, 'succeeded');
  assert.deepEqual(await computedLeft.result('answer').all(),
    [{total: 2, label: 'x'}, {total: 2, label: 'x'},
      {total: null, label: null}, {total: null, label: null}]);
  const filteredLeft = await client.startSource(
    readFileSync('join-filtered-left.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-filtered-left-' + suffix});
  assert.equal((await filteredLeft.wait()).status, 'succeeded');
  assert.deepEqual(await filteredLeft.result('answer').all(),
    [{a: 2}, {a: null}]);
  const prefilteredLeft = await client.startSource(
    readFileSync('join-prefiltered-left.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-prefiltered-left-' + suffix});
  assert.equal((await prefilteredLeft.wait()).status, 'succeeded');
  assert.deepEqual(await prefilteredLeft.result('answer').all(),
    [{a: 2, d: null}]);
  for (const [name, expected] of [
    ['filtered-demand', [{ratio: 10}]],
    ['case-demand', [{ratio: 0}, {ratio: 10}]],
  ]) {
    const attempt = await client.startSource(readFileSync('join-' + name + '.json',
      'utf8'), {format: 'json', requestId: 'packed-join-' + name + '-'
        + suffix});
    assert.equal((await attempt.wait()).status, 'succeeded');
    assert.deepEqual(await attempt.result('answer').all(), expected);
  }
}
async function checkOrderedJoin(client, suffix) {
  const execution = await client.startSource(
    readFileSync('join-ordered.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-ordered-' + suffix});
  const status = await execution.wait();
  assert.equal(status.status, 'succeeded', JSON.stringify(status));
  assert.deepEqual(await execution.result('answer').all(),
    [{a: 2, d: null}, {a: 1, d: 'x'}]);
  const hidden = await client.startSource(
    readFileSync('join-hidden-order.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-hidden-order-' + suffix});
  const hiddenStatus = await hidden.wait();
  assert.equal(hiddenStatus.status, 'succeeded', JSON.stringify(hiddenStatus));
  assert.deepEqual(await hidden.result('answer').all(),
    [{x: 2}, {x: 1}, {x: 1}]);
  const collision = await client.startSource(
    readFileSync('join-alias-priority.json', 'utf8'),
    {format: 'json', requestId: 'packed-join-alias-priority-' + suffix});
  const collisionStatus = await collision.wait();
  assert.equal(collisionStatus.status, 'succeeded',
    JSON.stringify(collisionStatus));
  assert.deepEqual(await collision.result('answer').all(), [{d: 2}]);
}
async function checkCollectionQuery(client, suffix) {
  const execution = await client.startSource(
    readFileSync('collection-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-collection-' + suffix});
  const status = await execution.wait();
  assert.equal(status.status, 'succeeded', JSON.stringify(status));
  const rows = await execution.result('answer').all();
  assert.equal(rows.length, 1);
  assert.equal(rows[0].labels, 'y|x|x|n');
  const keyed = await client.startSource(
    readFileSync('keyed-collection-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-keyed-collection-' + suffix});
  const keyedStatus = await keyed.wait();
  assert.equal(keyedStatus.status, 'succeeded', JSON.stringify(keyedStatus));
  assert.deepEqual(await keyed.result('answer').all(), [{ids: [2, 1]}]);
  const piped = await client.startSource(
    readFileSync('keyed-pipe-collection-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-keyed-pipe-collection-' + suffix});
  const pipeStatus = await piped.wait();
  assert.equal(pipeStatus.status, 'succeeded', JSON.stringify(pipeStatus));
  assert.deepEqual(await piped.result('answer').all(), [{ids: [2, 1]}]);
}
async function checkFailedProgram(client, source, requestId, resultNames) {
  const submit = () => client.startSource(source, {format: 'json', requestId});
  const execution = await submit();
  const status = await execution.wait();
  assert.equal(status.status, 'failed', JSON.stringify(status));
  assert.equal(status.control.physical_stop, 'confirmed');
  assert.equal(status.terminal_error.code, 'ACTQL_E_UNPUBLISHED_RUN');
  for (const name of resultNames) {
    await assert.rejects(execution.result(name).all(), {code: 'ResultUnavailable'});
  }
  const repeated = await submit();
  assert.deepEqual(repeated.ref, execution.ref);
  const replayed = await repeated.status();
  assert.equal(replayed.status, 'failed');
  assert.deepEqual(replayed.terminal_error, status.terminal_error);
}
async function checkSetQueries(client, suffix) {
  for (const [name, expected] of setExpectations) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(sortedRows(await execution.result('answer').all()),
      sortedRows(expected));
  }
}
async function checkChainedSet(client, suffix) {
  const expected = [{a: 3, b: 'z'}, {a: 2, b: 'y'},
    {a: 2, b: 'y'}, {a: 1, b: 'x'}];
  for (const name of ['chained-set-sql', 'chained-set-pipe']) {
    const execution = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
}
const acquiredDocument = readFileSync('source-program.json', 'utf8');
const capturedQueryDocument = readFileSync('captured-query.json', 'utf8');
const capturedCteDocument = readFileSync('captured-cte-query.json', 'utf8');
const capturedSubqueryDocument = readFileSync('captured-subquery.json', 'utf8');
const reusedCteDocument = readFileSync('reused-cte-query.json', 'utf8');
const usingCteDocument = readFileSync('using-cte-query.json', 'utf8');
const fullUsingCteDocument = readFileSync('full-using-cte-query.json', 'utf8');
const chainedCteDocument = readFileSync('chained-cte-query.json', 'utf8');
const capturedCteJoinBodyDocument = readFileSync(
  'captured-cte-join-body.json', 'utf8');
const capturedSetDocument = readFileSync('captured-set-query.json', 'utf8');
async function checkCapturedSet(client, suffix) {
  for (const [name, document] of [
    ['captured-set', capturedSetDocument],
    ['captured-pipe-set', readFileSync('captured-pipe-set-query.json', 'utf8')],
  ]) {
    const execution = await client.startSource(document,
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(sortedRows(await execution.result('answer').all()),
      sortedRows([{id: 3}, {id: 2}, {id: 3},
        {id: 3}, {id: 2}, {id: 3}]));
  }
  for (const [name, expected] of [
    ['captured-union-by-name',
      [{key: 3, value: 30}, {key: 2, value: 20}]],
    ['captured-intersect', [{id: 3}, {id: 2}]],
    ['captured-except', []],
  ]) {
    const current = await client.startSource(readFileSync(name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-' + name + '-' + suffix});
    const settled = await current.wait();
    assert.equal(settled.status, 'succeeded', JSON.stringify(settled));
    assert.deepEqual(sortedRows(await current.result('answer').all()),
      sortedRows(expected));
  }
}
async function checkCapturedCte(client, suffix) {
  const beforeSingle = physicalSourceStatements.length;
  const execution = await client.startSource(capturedCteDocument,
    {format: 'json', requestId: 'packed-captured-cte-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  const beforeSingleRead = physicalSourceStatements.length;
  assert.deepEqual(await execution.result('answer').all(),
    [{id: 3}, {id: 2}, {id: 3}]);
  if (suffix === 'local') {
    assert.equal(physicalSourceStatements.length, beforeSingleRead);
  }
  const singleAcquisitionStatements = physicalSourceStatements.length -
    beforeSingle;
  if (suffix === 'local') assert.ok(singleAcquisitionStatements > 0);
  const beforeReuse = physicalSourceStatements.length;
  const reused = await client.startSource(reusedCteDocument,
    {format: 'json', requestId: 'packed-reused-cte-' + suffix});
  assert.equal((await reused.wait()).status, 'succeeded');
  const beforeReusedRead = physicalSourceStatements.length;
  assert.deepEqual(sortedRows(await reused.result('answer').all()),
    sortedRows([
      {left_id: 3, right_id: 3}, {left_id: 3, right_id: 3},
      {left_id: 2, right_id: 2}, {left_id: 3, right_id: 3},
      {left_id: 3, right_id: 3},
    ]));
  // The HTTP Remote Host runs in the parent process; this child-process
  // counter observes only the embedded Local provider.
  if (suffix === 'local') {
    assert.equal(physicalSourceStatements.length, beforeReusedRead);
    assert.equal(physicalSourceStatements.length - beforeReuse,
      singleAcquisitionStatements);
  }
  const using = await client.startSource(usingCteDocument,
    {format: 'json', requestId: 'packed-using-cte-' + suffix});
  assert.equal((await using.wait()).status, 'succeeded');
  assert.deepEqual(sortedRows(await using.result('answer').all()),
    sortedRows([{id: 3}, {id: 3}, {id: 2}, {id: 3}, {id: 3}]));
  const fullUsing = await client.startSource(fullUsingCteDocument,
    {format: 'json', requestId: 'packed-full-using-cte-' + suffix});
  assert.equal((await fullUsing.wait()).status, 'succeeded');
  assert.deepEqual(sortedRows(await fullUsing.result('answer').all()),
    sortedRows([{id: 2, left_id: 2, right_id: null},
      {id: 3, left_id: null, right_id: 3}]));
  const chained = await client.startSource(chainedCteDocument,
    {format: 'json', requestId: 'packed-chained-cte-' + suffix});
  assert.equal((await chained.wait()).status, 'succeeded');
  assert.deepEqual(await chained.result('answer').all(),
    [{id: 3}, {id: 2}, {id: 3}]);
  const joinedBody = await client.startSource(capturedCteJoinBodyDocument,
    {format: 'json', requestId: 'packed-captured-cte-join-body-' + suffix});
  assert.equal((await joinedBody.wait()).status, 'succeeded');
  assert.deepEqual((await joinedBody.result('answer').all())
    .map(row => ({id: row.id, amount: row.amount})),
  [{id: 3, amount: 30}, {id: 3, amount: 30},
    {id: 3, amount: 30}, {id: 3, amount: 30}]);
  const computed = await client.startSource(
    readFileSync('captured-computed-cte-join-body.json', 'utf8'),
    {format: 'json', requestId: 'packed-captured-computed-cte-' + suffix});
  assert.equal((await computed.wait()).status, 'succeeded');
  assert.deepEqual(await computed.result('answer').all(),
    [{total: 6}, {total: 6}, {total: 6}, {total: 6}]);
}
async function checkCapturedSubquery(client, suffix) {
  const execution = await client.startSource(capturedSubqueryDocument,
    {format: 'json', requestId: 'packed-captured-subquery-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{id: 2}, {id: 3}]);
}
const distinctQueryDocument = readFileSync('distinct-query.json', 'utf8');
const distinctExpressionDocument = readFileSync(
  'distinct-expression-query.json', 'utf8');
async function checkDistinctExpression(client, suffix) {
  const execution = await client.startSource(distinctExpressionDocument,
    {format: 'json', requestId: 'packed-distinct-expression-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{next: 2}, {next: 3}, {next: 4}]);
}
const groupedQueryDocument = readFileSync('grouped-query.json', 'utf8');
const aliasGroupedDocument = readFileSync('alias-grouped-query.json', 'utf8');
async function checkAliasGrouped(client, suffix) {
  const execution = await client.startSource(aliasGroupedDocument,
    {format: 'json', requestId: 'packed-alias-grouped-' + suffix});
  const status = await execution.wait();
  assert.equal(status.status, 'succeeded', JSON.stringify(status));
  assert.deepEqual(await execution.result('answer').all(), [{id: 30, n: 2}]);
}
async function checkComputedGrouped(client, suffix) {
  const execution = await client.startSource(
    readFileSync('computed-grouped-query.json', 'utf8'),
    {format: 'json', requestId: 'packed-computed-grouped-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(sortedRows(await execution.result('answer').all()),
    sortedRows([{bucket: 31, n: 2}, {bucket: null, n: 1},
      {bucket: 21, n: 1}]));
}
const analyticQueryDocument = readFileSync('analytic-query.json', 'utf8');
async function checkAnalyticCases(client, suffix) {
  const cases = JSON.parse(readFileSync('analytic-cases.json', 'utf8'));
  for (const [name, expected] of cases) {
    const execution = await client.startSource(
      readFileSync('analytic-' + name + '.json', 'utf8'),
      {format: 'json', requestId: 'packed-analytic-' + name + '-' + suffix});
    const status = await execution.wait();
    assert.equal(status.status, 'succeeded', JSON.stringify(status));
    assert.deepEqual(await execution.result('answer').all(), expected);
  }
}
const extendedQueryDocument = readFileSync('extended-query.json', 'utf8');
const pipeSetQueryDocument = readFileSync('pipe-set-query.json', 'utf8');
const pipeSetGroupedDocument = readFileSync('pipe-set-grouped-query.json',
  'utf8');
const segmentedDocument = readFileSync('segmented-join-program.json', 'utf8');
const segmentedResultsDocument = readFileSync(
  'segmented-results-program.json', 'utf8');
async function checkSegmentedProgram(client, suffix) {
  const execution = await client.startSource(segmentedDocument, {format: 'json',
    requestId: 'packed-segmented-join-' + suffix});
  const status = await execution.wait();
  assert.equal(status.status, 'succeeded', JSON.stringify(status));
  assert.deepEqual(await execution.result('answer').all(),
    [{a: 2, d: null}]);
  const attached = await client.attach(execution.ref);
  assert.deepEqual(attached.ref, execution.ref);
  assert.deepEqual(await attached.result('answer').all(),
    [{a: 2, d: null}]);
}
async function checkSegmentedResults(client, suffix) {
  const execution = await client.startSource(segmentedResultsDocument,
    {format: 'json', requestId: 'packed-segmented-results-' + suffix});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('answer').all(),
    [{a: 2, d: null}]);
  assert.deepEqual(await execution.result('last').all(), [{a: 2}]);
}
async function runApplication(options, requestId) {
  const client = await connect(options);
  const execution = await client.startSource(document, {format: 'json', requestId});
  const settled = await execution.wait();
  assert.equal(settled.status, 'succeeded');
  const rows = await execution.result('answer').all();
  return {client, execution, rows};
}
async function runAcquiredApplication(options, requestId) {
  const client = await connect(options);
  const execution = await client.startSource(acquiredDocument, {format: 'json',
    requestId, parameters: {minimum: 1}});
  assert.equal((await execution.wait()).status, 'succeeded');
  const resultB = execution.result('b');
  const b = await resultB.all();
  const c = await execution.result('c').all();
  assert.deepEqual(b.map(row => row.id).sort(), [2, 3, 3]);
  assert.deepEqual(c.map(row => row.id).sort(), [3, 3]);
  await assert.rejects(resultB.all({maxRows: 1}),
    {code: 'ResultRetainedLimit'});
  const reader = resultB.rows();
  assert.deepEqual(await Array.fromAsync(reader), b);
  assert.equal(reader.state(), 'complete');
  assert.equal((await resultB.deliveryAttempt(reader.attemptId)).kind,
    'found');
  const originalSubmission = getSubmissionOutcome(execution);
  assert.equal(originalSubmission.kind, 'ready');
  const originalLookup = await client.lookupSubmission(originalSubmission.submissionRef);
  assert.equal(originalLookup.kind, 'ready');
  assert.deepEqual(originalLookup.admission.ref, execution.ref);
  const replayed = await client.startSource(acquiredDocument, {format: 'json',
    requestId, parameters: {minimum: 1}});
  assert.deepEqual(replayed.ref, execution.ref);
  assert.deepEqual(getSubmissionOutcome(replayed).submissionRef, originalSubmission.submissionRef);
  await assert.rejects(client.startSource(acquiredDocument, {format: 'json',
    requestId, parameters: {minimum: 2}}),
  error => {
    assert.equal(error.code, 'RequestConflict');
    const attempt = getSubmissionAttempt(error);
    assert.equal(attempt.kind, 'conflict');
    assert.equal(attempt.reason, 'intent');
    assert.equal(attempt.requestName, requestId);
    assert.equal(getSubmissionOutcome(error), undefined);
    return true;
  });
  return {client, execution, b, c};
}
// Focused review acceptance still uses packed artifacts and both real Hosts.
// The default CI invocation continues to execute the full matrix.
if (process.env.ACTQL_PROJECTION_ONLY === '1') {
  const directory = process.env.ACTQL_TEST_PROJECTION_LOCAL_DIRECTORY;
  assert(directory);
  const local = await connect({mode: 'local', owner: 'local',
    durability: 'durable', installation: {directory}});
  try {
    await checkCurrentGraph(local, 'projection-local');
    await checkOrderScopes(local, 'projection-local');
  } finally { await local.close(); }
  globalThis.fetch = originalFetch;
  const remote = await connect({mode: 'remote', endpoint: process.env.ACTQL_TEST_REMOTE_ENDPOINT,
    token: 'fixture-token', durability: 'durable'});
  try {
    await checkCurrentGraph(remote, 'projection-remote');
    await checkOrderScopes(remote, 'projection-remote');
  } finally { await remote.close(); }
  process.exit(0);
}
const {client: installedLocal, execution, rows} = await runApplication(
  {mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: process.env.ACTQL_TEST_VALUES_DIRECTORY}},
  'packed-standard-values');
assert.equal(execution.profile.durability, 'durable');
assert.equal((await execution.status()).status, 'succeeded');
assert.deepEqual(rows, [{id: 1}, {id: 2}]);
const terminalCancellation = await execution.cancel();
assert.equal(terminalCancellation.kind, 'already_satisfied');
assert.equal(terminalCancellation.cancellation.kind, 'already_terminal');
assert.deepEqual(terminalCancellation.cancellation.ref, execution.ref);
assert.equal((await execution.status()).control.physical_stop, 'confirmed');
await assert.rejects(execution.result('answer').all({maxRows: 1}),
  {code: 'ResultRetainedLimit'});
const reader = execution.result('answer').rows();
assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
assert.equal(reader.state(), 'complete');
assert.equal((await execution.result('answer')
  .deliveryAttempt(reader.attemptId)).kind, 'found');
const valuesSubmission = getSubmissionOutcome(execution);
assert.equal(valuesSubmission.kind, 'ready');
const valuesLookup = await installedLocal.lookupSubmission(valuesSubmission.submissionRef);
assert.equal(valuesLookup.kind, 'ready');
assert.deepEqual(valuesLookup.admission.ref, execution.ref);
assert.deepEqual((await installedLocal.attach(execution.ref)).ref,
  execution.ref);
const valuesQueryLocal = await installedLocal.startSource(valuesQueryDocument,
  {format: 'json', requestId: 'packed-query-values-local'});
assert.equal((await valuesQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await valuesQueryLocal.result('answer').all(),
  [{id: 1}, {id: 2}]);
const nestedQueryLocal = await installedLocal.startSource(nestedQueryDocument,
  {format: 'json', requestId: 'packed-query-nested-values-local'});
assert.equal((await nestedQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await nestedQueryLocal.result('answer').all(),
  expectedNestedRows);
const computedValuesQueryLocal = await installedLocal.startSource(
  computedValuesQueryDocument,
  {format: 'json', requestId: 'packed-query-computed-values-local'});
assert.equal((await computedValuesQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await computedValuesQueryLocal.result('answer').all(),
  [{id: 2}]);
await checkOrderScopes(installedLocal, 'local');
await checkQueryPair(installedLocal, 'local');
await checkValuesCte(installedLocal, 'local');
await checkPipeSnapshots(installedLocal, 'local');
await checkNullOrder(installedLocal, 'local');
await checkGlobalCounts(installedLocal, 'local');
const extendedLocal = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: process.env.ACTQL_TEST_VALUES_EXTENDED_DIRECTORY}});
await checkNumericAggregate(extendedLocal, 'local');
await checkAnalyticPeers(extendedLocal, 'local');
await checkJoinSubquery(extendedLocal, 'local');
await checkCteJoinBody(extendedLocal, 'local');
await checkFilteredSubqueryJoin(extendedLocal, 'local');
await checkFullUsingValues(extendedLocal, 'local');
await checkConcat(extendedLocal, 'local');
const setQueryLocal = await extendedLocal.startSource(setQueryDocument,
  {format: 'json', requestId: 'packed-set-query-local'});
const setQueryLocalStatus = await setQueryLocal.wait();
assert.equal(setQueryLocalStatus.status, 'succeeded',
  JSON.stringify(setQueryLocalStatus));
assert.deepEqual(await setQueryLocal.result('answer').all(), expectedUnionRows);
await checkSetQueries(extendedLocal, 'local');
await checkChainedSet(extendedLocal, 'local');
await checkJoinCases(extendedLocal, 'local');
await checkCollectionQuery(extendedLocal, 'local');
await checkFailedProgram(extendedLocal, readFileSync('eager-and-query.json', 'utf8'),
  'packed-eager-and-local', ['answer']);
await checkOrderedJoin(extendedLocal, 'local');
const pipeUnionLocal = await extendedLocal.startSource(pipeUnionQueryDocument,
  {format: 'json', requestId: 'packed-pipe-union-local'});
assert.equal((await pipeUnionLocal.wait()).status, 'succeeded');
assert.deepEqual(await pipeUnionLocal.result('answer').all(), expectedUnionRows);
const localAcquiredCleanups = [];
const acquiredLocal = await runAcquiredApplication(
  {mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: process.env.ACTQL_TEST_ACQUIRED_DIRECTORY, authorization: {
      observe(event, detail) {
        if (event === 'dispatch_cleanup_completed') localAcquiredCleanups.push(detail.ref);
      },
    }}},
  'packed-acquired-local');
assert.deepEqual(localAcquiredCleanups, [acquiredLocal.execution.ref]);
const capturedQueryLocal = await acquiredLocal.client.startSource(capturedQueryDocument,
  {format: 'json', requestId: 'packed-captured-query-local'});
assert.equal((await capturedQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await capturedQueryLocal.result('answer').all(),
  [{id: 3}, {id: 2}, {id: 3}]);
await checkAnalyticCases(acquiredLocal.client, 'local');
await checkCapturedCte(acquiredLocal.client, 'local');
await checkCapturedSet(acquiredLocal.client, 'local');
await checkAliasGrouped(acquiredLocal.client, 'local');
await checkComputedGrouped(acquiredLocal.client, 'local');
await checkCapturedSubquery(acquiredLocal.client, 'local');
const distinctQueryLocal = await acquiredLocal.client.startSource(distinctQueryDocument,
  {format: 'json', requestId: 'packed-distinct-query-local'});
assert.equal((await distinctQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await distinctQueryLocal.result('answer').all(),
  [{id: 2}, {id: 3}]);
await checkDistinctExpression(acquiredLocal.client, 'local');
const groupedQueryLocal = await acquiredLocal.client.startSource(groupedQueryDocument,
  {format: 'json', requestId: 'packed-grouped-query-local'});
assert.equal((await groupedQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await groupedQueryLocal.result('answer').all(),
  [{id: 3, n: 2}]);
const analyticQueryLocal = await acquiredLocal.client.startSource(analyticQueryDocument,
  {format: 'json', requestId: 'packed-analytic-query-local'});
assert.equal((await analyticQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await analyticQueryLocal.result('answer').all(),
  [{id: 3, ranking: 3}, {id: 1, ranking: 1},
    {id: 2, ranking: 2}, {id: 3, ranking: 3}]);
const extendedQueryLocal = await acquiredLocal.client.startSource(extendedQueryDocument,
  {format: 'json', requestId: 'packed-extended-query-local'});
assert.equal((await extendedQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await extendedQueryLocal.result('answer').all(),
  [{id: 3, adjusted: 31}, {id: 1, adjusted: null},
    {id: 2, adjusted: 21}, {id: 3, adjusted: 31}]);
const pipeSetQueryLocal = await acquiredLocal.client.startSource(pipeSetQueryDocument,
  {format: 'json', requestId: 'packed-pipe-set-query-local'});
assert.equal((await pipeSetQueryLocal.wait()).status, 'succeeded');
assert.deepEqual(await pipeSetQueryLocal.result('answer').all(),
  [{old_id: 3, old_amount: 30, id: 30, amount: 3},
    {old_id: 1, old_amount: null, id: null, amount: 1},
    {old_id: 2, old_amount: 20, id: 20, amount: 2},
    {old_id: 3, old_amount: 30, id: 30, amount: 3}]);
const pipeSetGroupedLocal = await acquiredLocal.client.startSource(
  pipeSetGroupedDocument,
  {format: 'json', requestId: 'packed-pipe-set-grouped-local'});
assert.equal((await pipeSetGroupedLocal.wait()).status, 'succeeded');
assert.deepEqual(await pipeSetGroupedLocal.result('answer').all(),
  [{id: 20, n: 1}, {id: 30, n: 2}]);
assert.deepEqual((await acquiredLocal.client.attach(
  acquiredLocal.execution.ref)).ref, acquiredLocal.execution.ref);
const acquiredStarted = await acquiredLocal.client.start(
  JSON.parse(acquiredDocument), {requestId: 'packed-acquired-start',
    parameters: {minimum: 1}});
assert.equal((await acquiredStarted.wait()).status, 'succeeded');
assert.deepEqual(await acquiredStarted.result('b').all(), acquiredLocal.b);
const inspectedAcquired = await acquiredStarted.inspect();
assert.deepEqual(inspectedAcquired.run_ref, acquiredStarted.ref);
assert.equal(inspectedAcquired.run_state?.status, 'succeeded');
const acquiredControlRevision = inspectedAcquired.run_state.control_revision;
assert(Number.isSafeInteger(acquiredControlRevision));
const acquiredTerminalCancellation = await acquiredStarted.cancel({expectedRevision: acquiredControlRevision});
assert.equal(acquiredTerminalCancellation.kind, 'already_satisfied');
assert.equal(acquiredTerminalCancellation.cancellation.kind, 'already_terminal');
assert.deepEqual(acquiredTerminalCancellation.cancellation.ref, acquiredStarted.ref);
writeFileSync('acquired-local-ref.json',
  JSON.stringify(acquiredLocal.execution.ref));
writeFileSync('acquired-local-submission-ref.json',
  JSON.stringify(getSubmissionOutcome(acquiredLocal.execution).submissionRef), {mode: 0o600});
await acquiredLocal.client.close();
writeFileSync('run-ref.json', JSON.stringify(execution.ref));
writeFileSync('run-submission-ref.json',
  JSON.stringify(getSubmissionOutcome(execution).submissionRef), {mode: 0o600});
const nullable = JSON.parse(document);
nullable.id = 'client-nullable-values';
nullable.stages[0].steps[0].values.schema.id.nullable = true;
nullable.stages[0].steps[0].values.rows = [{id: null}, {id: 3}];
const nullableRun = await extendedLocal.startSource(JSON.stringify(nullable),
  {format: 'json', requestId: 'packed-nullable-values'});
assert.equal((await nullableRun.wait()).status, 'succeeded');
assert.deepEqual(await nullableRun.result('answer').all(),
  [{id: null}, {id: 3}]);
const empty = JSON.parse(document);
empty.id = 'client-empty-values';
empty.stages[0].steps[0].values.rows = [];
const emptyRun = await extendedLocal.startSource(JSON.stringify(empty),
  {format: 'json', requestId: 'packed-empty-values'});
assert.equal((await emptyRun.wait()).status, 'succeeded');
assert.deepEqual(await emptyRun.result('answer').all(), []);
const computed = JSON.parse(document);
computed.id = 'client-values-filtered';
computed.stages[0].steps.push({filter: 'id > 1', as: 'filtered'});
computed.stages[0].results.rows.from = 'filtered';
const computedDocument = JSON.stringify(computed);
const computedLocal = await extendedLocal.startSource(computedDocument,
  {format: 'json', requestId: 'packed-computed-local'});
const computedLocalState = await computedLocal.wait();
assert.equal(computedLocalState.status, 'succeeded',
  JSON.stringify(computedLocalState));
assert.deepEqual(await computedLocal.result('answer').all(), [{id: 2}]);
await checkSegmentedProgram(extendedLocal, 'local');
await checkSegmentedResults(extendedLocal, 'local');
await extendedLocal.close();
const replayedValues = await installedLocal.startSource(document, {format: 'json',
  requestId: 'packed-standard-values'});
assert.deepEqual(replayedValues.ref, execution.ref);
assert.deepEqual(getSubmissionOutcome(replayedValues).submissionRef, valuesSubmission.submissionRef);
const conflictingProgram = JSON.parse(document);
assert.equal(conflictingProgram.stages[0].steps[0].values.rows[1].id, 2);
conflictingProgram.stages[0].steps[0].values.rows[1].id = 3;
await assert.rejects(installedLocal.startSource(JSON.stringify(conflictingProgram),
  {format: 'json', requestId: 'packed-standard-values'}),
  error => {
    assert.equal(error.code, 'RequestConflict');
    const attempt = getSubmissionAttempt(error);
    assert.equal(attempt.kind, 'conflict');
    assert.equal(attempt.reason, 'intent');
    assert.equal(attempt.requestName, 'packed-standard-values');
    assert.equal(getSubmissionOutcome(error), undefined);
    return true;
  });
await installedLocal.close();
assert.equal(calls.length, connected.length);
globalThis.fetch = originalFetch;
const remoteOptions = {mode: 'remote',
  endpoint: process.env.ACTQL_TEST_REMOTE_ENDPOINT, token: 'fixture-token',
  durability: 'durable'};
const remoteAcquiredOptions = {...remoteOptions, endpoint: process.env.ACTQL_TEST_ACQUIRED_ENDPOINT};
const {client: installedRemote, execution: remoteExecution,
  rows: remoteRows} = await runApplication(remoteOptions,
  'packed-remote-values');
assert.deepEqual(remoteRows, rows);
const valuesQueryRemote = await installedRemote.startSource(valuesQueryDocument,
  {format: 'json', requestId: 'packed-query-values-remote'});
assert.equal((await valuesQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await valuesQueryRemote.result('answer').all(),
  [{id: 1}, {id: 2}]);
const nestedQueryRemote = await installedRemote.startSource(nestedQueryDocument,
  {format: 'json', requestId: 'packed-query-nested-values-remote'});
assert.equal((await nestedQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await nestedQueryRemote.result('answer').all(),
  expectedNestedRows);
const computedValuesQueryRemote = await installedRemote.startSource(
  computedValuesQueryDocument,
  {format: 'json', requestId: 'packed-query-computed-values-remote'});
assert.equal((await computedValuesQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await computedValuesQueryRemote.result('answer').all(),
  [{id: 2}]);
await checkOrderScopes(installedRemote, 'remote');
await checkQueryPair(installedRemote, 'remote');
await checkValuesCte(installedRemote, 'remote');
await checkPipeSnapshots(installedRemote, 'remote');
await checkNullOrder(installedRemote, 'remote');
await checkGlobalCounts(installedRemote, 'remote');
const extendedRemote = await connect({...remoteOptions, endpoint: process.env.ACTQL_TEST_VALUES_EXTENDED_ENDPOINT});
await checkNumericAggregate(extendedRemote, 'remote');
await checkAnalyticPeers(extendedRemote, 'remote');
await checkConcat(extendedRemote, 'remote');
await checkJoinSubquery(extendedRemote, 'remote');
await checkCteJoinBody(extendedRemote, 'remote');
await checkFilteredSubqueryJoin(extendedRemote, 'remote');
await checkFullUsingValues(extendedRemote, 'remote');
const setQueryRemote = await extendedRemote.startSource(setQueryDocument,
  {format: 'json', requestId: 'packed-set-query-remote'});
assert.equal((await setQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await setQueryRemote.result('answer').all(), expectedUnionRows);
await checkSetQueries(extendedRemote, 'remote');
await checkChainedSet(extendedRemote, 'remote');
await checkJoinCases(extendedRemote, 'remote');
await checkCollectionQuery(extendedRemote, 'remote');
await checkFailedProgram(extendedRemote, readFileSync('eager-and-query.json', 'utf8'),
  'packed-eager-and-remote', ['answer']);
await checkOrderedJoin(extendedRemote, 'remote');
const pipeUnionRemote = await extendedRemote.startSource(pipeUnionQueryDocument,
  {format: 'json', requestId: 'packed-pipe-union-remote'});
assert.equal((await pipeUnionRemote.wait()).status, 'succeeded');
assert.deepEqual(await pipeUnionRemote.result('answer').all(), expectedUnionRows);
await checkSegmentedProgram(extendedRemote, 'remote');
await checkSegmentedResults(extendedRemote, 'remote');
const failingSegmented = JSON.parse(segmentedResultsDocument);
failingSegmented.id = 'fixture.segmented_results_failure';
failingSegmented.stages[2].steps[0].filter.gt[0] =
  {divide: [{literal: 10}, {subtract: [{field: 'a'}, {literal: 2}]}]};
await checkFailedProgram(extendedRemote, JSON.stringify(failingSegmented),
  'packed-segmented-failure', ['answer', 'last']);
const acquiredRemote = await runAcquiredApplication(remoteAcquiredOptions,
  'packed-acquired-remote');
assert.deepEqual(await acquiredRemote.client.lookupRequest('packed-never-submitted'), {kind: 'not_found'});
const capturedQueryRemote = await acquiredRemote.client.startSource(
  capturedQueryDocument,
  {format: 'json', requestId: 'packed-captured-query-remote'});
assert.equal((await capturedQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await capturedQueryRemote.result('answer').all(),
  [{id: 3}, {id: 2}, {id: 3}]);
await checkAnalyticCases(acquiredRemote.client, 'remote');
await checkCapturedCte(acquiredRemote.client, 'remote');
await checkCapturedSet(acquiredRemote.client, 'remote');
await checkAliasGrouped(acquiredRemote.client, 'remote');
await checkComputedGrouped(acquiredRemote.client, 'remote');
await checkCapturedSubquery(acquiredRemote.client, 'remote');
const distinctQueryRemote = await acquiredRemote.client.startSource(
  distinctQueryDocument,
  {format: 'json', requestId: 'packed-distinct-query-remote'});
assert.equal((await distinctQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await distinctQueryRemote.result('answer').all(),
  [{id: 2}, {id: 3}]);
await checkDistinctExpression(acquiredRemote.client, 'remote');
const groupedQueryRemote = await acquiredRemote.client.startSource(
  groupedQueryDocument,
  {format: 'json', requestId: 'packed-grouped-query-remote'});
assert.equal((await groupedQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await groupedQueryRemote.result('answer').all(),
  [{id: 3, n: 2}]);
const analyticQueryRemote = await acquiredRemote.client.startSource(
  analyticQueryDocument,
  {format: 'json', requestId: 'packed-analytic-query-remote'});
assert.equal((await analyticQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await analyticQueryRemote.result('answer').all(),
  [{id: 3, ranking: 3}, {id: 1, ranking: 1},
    {id: 2, ranking: 2}, {id: 3, ranking: 3}]);
const extendedQueryRemote = await acquiredRemote.client.startSource(
  extendedQueryDocument,
  {format: 'json', requestId: 'packed-extended-query-remote'});
assert.equal((await extendedQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await extendedQueryRemote.result('answer').all(),
  [{id: 3, adjusted: 31}, {id: 1, adjusted: null},
    {id: 2, adjusted: 21}, {id: 3, adjusted: 31}]);
const pipeSetQueryRemote = await acquiredRemote.client.startSource(
  pipeSetQueryDocument,
  {format: 'json', requestId: 'packed-pipe-set-query-remote'});
assert.equal((await pipeSetQueryRemote.wait()).status, 'succeeded');
assert.deepEqual(await pipeSetQueryRemote.result('answer').all(),
  [{old_id: 3, old_amount: 30, id: 30, amount: 3},
    {old_id: 1, old_amount: null, id: null, amount: 1},
    {old_id: 2, old_amount: 20, id: 20, amount: 2},
    {old_id: 3, old_amount: 30, id: 30, amount: 3}]);
const pipeSetGroupedRemote = await acquiredRemote.client.startSource(
  pipeSetGroupedDocument,
  {format: 'json', requestId: 'packed-pipe-set-grouped-remote'});
assert.equal((await pipeSetGroupedRemote.wait()).status, 'succeeded');
assert.deepEqual(await pipeSetGroupedRemote.result('answer').all(),
  [{id: 20, n: 1}, {id: 30, n: 2}]);
assert.deepEqual(acquiredRemote.b, acquiredLocal.b);
assert.deepEqual(acquiredRemote.c, acquiredLocal.c);
assert.deepEqual((await acquiredRemote.client.attach(
  acquiredRemote.execution.ref)).ref, acquiredRemote.execution.ref);
const acquiredRemoteStarted = await acquiredRemote.client.start(
  JSON.parse(acquiredDocument), {requestId: 'packed-acquired-remote-start',
    parameters: {minimum: 1}});
assert.equal((await acquiredRemoteStarted.wait()).status, 'succeeded');
assert.deepEqual(await acquiredRemoteStarted.result('b').all(),
  acquiredLocal.b);
writeFileSync('acquired-remote-ref.json', JSON.stringify(acquiredRemote.execution.ref));
writeFileSync('acquired-remote-submission-ref.json',
  JSON.stringify(getSubmissionOutcome(acquiredRemote.execution).submissionRef), {mode: 0o600});
const orderedAcquired = JSON.parse(acquiredDocument);
orderedAcquired.id = 'physical-example-ordered';
orderedAcquired.stages[2].steps.push({from: 'out',
  sort: [{id: 'desc'}], as: 'sorted'});
orderedAcquired.stages[2].results.r.from = 'sorted';
const orderedDocument = JSON.stringify(orderedAcquired);
const variantLocal = await connect({mode: 'local', owner: 'local',
  durability: 'durable', installation: {directory: process.env.ACTQL_TEST_ACQUIRED_DIRECTORY}});
const orderedLocal = await variantLocal.startSource(orderedDocument,
  {format: 'json', requestId: 'packed-acquired-ordered-local',
    parameters: {minimum: 1}});
assert.equal((await orderedLocal.wait()).status, 'succeeded');
assert.deepEqual((await orderedLocal.result('b').all()).map(row => row.id),
  [3, 3, 2]);
const orderedRemote = await acquiredRemote.client.startSource(orderedDocument,
  {format: 'json', requestId: 'packed-acquired-ordered-remote',
    parameters: {minimum: 1}});
assert.equal((await orderedRemote.wait()).status, 'succeeded');
assert.deepEqual((await orderedRemote.result('b').all()).map(row => row.id),
  [3, 3, 2]);
const emptyLocal = await variantLocal.startSource(acquiredDocument,
  {format: 'json', requestId: 'packed-acquired-empty-local',
    parameters: {minimum: 9}});
assert.equal((await emptyLocal.wait()).status, 'succeeded');
assert.deepEqual(await emptyLocal.result('b').all(), []);
const emptyRemote = await acquiredRemote.client.startSource(acquiredDocument,
  {format: 'json', requestId: 'packed-acquired-empty-remote',
    parameters: {minimum: 9}});
assert.equal((await emptyRemote.wait()).status, 'succeeded');
assert.deepEqual(await emptyRemote.result('b').all(), []);
const nullableAcquired = JSON.parse(acquiredDocument);
nullableAcquired.id = 'physical-example-nullable';
nullableAcquired.stages[0].steps[1].select = ['id', 'amount'];
nullableAcquired.stages[0].results.r.fields = ['id', 'amount'];
nullableAcquired.stages[2].steps[1].select = ['amount', 'id'];
nullableAcquired.stages[2].results.r.fields = ['amount', 'id'];
const nullableDocument = JSON.stringify(nullableAcquired);
const expectedNullable = [{id: 1, amount: null}, {id: 2, amount: 20},
  {id: 3, amount: 30}, {id: 3, amount: 30}];
const nullableLocal = await variantLocal.startSource(nullableDocument,
  {format: 'json', requestId: 'packed-acquired-nullable-local',
    parameters: {minimum: 0}});
assert.equal((await nullableLocal.wait()).status, 'succeeded');
assert.deepEqual((await nullableLocal.result('b').all())
  .sort((left, right) => left.id - right.id), expectedNullable);
const nullableRemote = await acquiredRemote.client.startSource(nullableDocument,
  {format: 'json', requestId: 'packed-acquired-nullable-remote',
    parameters: {minimum: 0}});
assert.equal((await nullableRemote.wait()).status, 'succeeded');
assert.deepEqual((await nullableRemote.result('b').all())
  .sort((left, right) => left.id - right.id), expectedNullable);
await variantLocal.close();
await acquiredRemote.client.close();
const computedRemote = await extendedRemote.startSource(computedDocument,
  {format: 'json', requestId: 'packed-computed-remote'});
assert.equal((await computedRemote.wait()).status, 'succeeded');
assert.deepEqual(await computedRemote.result('answer').all(), [{id: 2}]);
await extendedRemote.close();
assert.equal((await remoteExecution.status()).status, 'succeeded');
assert.deepEqual((await installedRemote.attach(remoteExecution.ref)).ref,
  remoteExecution.ref);
const remoteSubmission = getSubmissionOutcome(remoteExecution);
assert.equal(remoteSubmission.kind, 'ready');
const remoteLookup = await installedRemote.lookupSubmission(remoteSubmission.submissionRef);
assert.equal(remoteLookup.kind, 'ready');
assert.deepEqual(remoteLookup.admission.ref, remoteExecution.ref);
writeFileSync('remote-ref.json', JSON.stringify(remoteExecution.ref));
writeFileSync('remote-submission-ref.json', JSON.stringify(remoteSubmission.submissionRef), {mode: 0o600});
await assert.rejects(remoteExecution.result('answer').all({maxRows: 1}),
  {code: 'ResultRetainedLimit'});
let remoteReplyLost = false;
let remoteLostSubmissionRef;
globalThis.fetch = async (url, options) => {
  const reply = await originalFetch(url, options);
  if (!remoteReplyLost && new URL(url).pathname === '/actql/client/0.1/submit-named-intent') {
    remoteReplyLost = true;
    await reply.arrayBuffer();
    throw new Error('RemoteAcceptanceReplyLost');
  }
  return reply;
};
try {
  await assert.rejects(installedRemote.startSource(document, {format: 'json',
    requestId: 'packed-remote-lost-ack'}), error => {
    assert.equal(error.code, 'SubmissionUnknown');
    assert.equal(error.requestId, 'packed-remote-lost-ack');
    remoteLostSubmissionRef = getSubmissionInput(error).submissionRef;
    assert(remoteLostSubmissionRef);
    return true;
  });
} finally { globalThis.fetch = originalFetch; }
assert.equal(remoteReplyLost, true);
const recoveredRemote = await installedRemote.lookupSubmission(remoteLostSubmissionRef);
assert.equal(recoveredRemote.kind, 'ready');
assert.deepEqual(recoveredRemote.submissionRef, remoteLostSubmissionRef);
const resumedRemote = await installedRemote.attach(recoveredRemote.admission.ref);
assert.deepEqual(resumedRemote.ref, recoveredRemote.admission.ref);
assert.equal((await resumedRemote.wait()).status, 'succeeded');
assert.deepEqual(await resumedRemote.result('answer').all(), rows);
const {verifyAcquiredLostAck} = await import('./adopted-acquired-lost-ack.mjs');
await verifyAcquiredLostAck(acquiredDocument, acquiredLocal.b);
await installedRemote.close();
const local = await connectInProcess({mode: 'local', owner: 'local'}, {
  async perform(operation) {
    assert.equal(operation, 'connect');
    return {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
      durability: 'volatile', scopeRef: 'embedded-scope',
      capabilities: [], limits: {maxReadWireBytes: 1024,
        maxRowWireBytes: 512, maxRowRetainedValueBytes: 512,
        maxRetainedValueBytes: 1024, maxRows: 10, maxBatchRows: 10,
        maxBatchRetainedValueBytes: 1024}};
  },
});
assert.equal(local.profile.owner, 'local');
assert.equal(calls.length, connected.length);
local.close();
`);
if (projectionOnly) {
  const localDirectory = join(root, 'projection-local-state');
  const remoteDirectory = join(root, 'projection-remote-state');
  const graphFixture = {sourceOnly: false, standardResultStore: true, installation: root,
    cases: [{results: {answer: {}}}], observeDispatch() {}};
  await openNativeGraphSourceHost({...graphFixture, stateDirectory: localDirectory}, async () => {});
  const installedRequire = createRequire(join(root, 'package.json'));
  const {openInstalledRemoteHttpHost}: typeof import('../packages/local-node/http-host.mjs') =
    await import(pathToFileURL(installedRequire.resolve('@actql/local-node/http-host')).href);
  const host = await openNativeGraphSourceHost({...graphFixture, stateDirectory: remoteDirectory},
    openInstalledRemoteHttpHost);
  const server = createServer({
    key: await readFile(join(root, 'remote.key')),
    cert: await readFile(join(root, 'remote.crt')),
  }, host.handler);
  try {
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    await runAsync(process.execPath, ['smoke.mjs'], root, {
      ACTQL_TEST_REMOTE_ENDPOINT: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      ACTQL_TEST_PROJECTION_LOCAL_DIRECTORY: localDirectory,
      ACTQL_PROJECTION_ONLY: '1',
      NODE_EXTRA_CA_CERTS: join(root, 'remote.crt'),
    });
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise<void>((resolve, reject) =>
        server.close(error => error ? reject(error) : resolve()));
    } finally { await host.close(); }
  }
  console.log('packed projection Local and HTTPS smoke passed');
  scratch.passed();
  process.exit(0);
}
const localValues = join(root, 'values-local');
const localExtendedValues = join(root, 'extended-values-local');
const localAcquired = join(root, 'acquired-local');
const remoteValues = join(root, 'values-https');
const remoteExtendedValues = join(root, 'extended-values-https');
const remoteAcquired = join(root, 'acquired-https');
const cancelledAcquired = join(root, 'cancelled-acquired');
// Keep the independent query groups within their installed Host lifetimes.
// The baseline Run remains on its original Host for the cold identity proof.
for (const directory of [localValues, localExtendedValues, remoteValues, remoteExtendedValues]) {
  await openNativeGraphSourceHost({sourceOnly: false, standardResultStore: true, cancelRun: true,
    installation: root, stateDirectory: directory, cases: [{results: {answer: {}, last: {}}}],
    observeDispatch() {}}, async () => {});
}
for (const [directory, configuredHttps] of [
  [localAcquired, false], [remoteAcquired, true], [cancelledAcquired, true],
] as const) {
  await adoptDistributionDuckDb({directory, configuredHttps, cancellation: true,
    sources: [{database: databasePath, schema: 'main', table: 'records', sourceRef: sourceSelector.source_ref,
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
    checkedEnvironment: sourceEnvironment, capacity: hostCapacityPolicy,
    resultNames: ['answer', 'b', 'c'], standardResultStore: true, environment});
}
for (const file of ['packed-adopted-source-free.mjs', 'release-sourcefree-io.mjs',
  'packed-distribution-run-control.mjs']) {
  await copyFile(join(repository, 'scripts/fixtures', file), join(root, file));
}
const {withPackedAdoptedHost}: typeof import('./fixtures/packed-adopted-source-free.mjs') =
  await import(pathToFileURL(join(root, 'packed-adopted-source-free.mjs')).href);
const tls = {key: await readFile(join(root, 'remote.key')), cert: await readFile(join(root, 'remote.crt'))};
async function withMatrix(entry: string, extended: boolean) {
  let starts = 0;
  const acquiredCleanups: RunReference[] = [];
  const lastStartedRuns = new Map<string, RunReference>();
  const observe = (directory: string) => (event: string, {ref}: {ref: RunReference}) => {
    if (event === 'physical_start_reserved') {
      starts++;
      lastStartedRuns.set(directory, ref);
    }
    if (directory === remoteAcquired && event === 'dispatch_cleanup_completed') acquiredCleanups.push(ref);
  };
  const reportCloseError = (directory: string) => (error: unknown) => {
    console.error('Packed Node Client HTTPS Host close failed',
      {entry, directory, lastStartedRun: lastStartedRuns.get(directory)}, error);
  };
  await withPackedAdoptedHost({mode: 'remote', tls, directory: remoteValues,
    realization: 'source-free-values', observe: observe(remoteValues),
    onHostCloseError: reportCloseError(remoteValues)}, values =>
    withPackedAdoptedHost({mode: 'remote', tls, directory: remoteAcquired,
      realization: 'duckdb-acquired', observe: observe(remoteAcquired),
      onHostCloseError: reportCloseError(remoteAcquired)}, acquired => {
      assert(values.mode === 'remote' && acquired.mode === 'remote');
      const runMatrix = (extendedEndpoint?: string | URL) => runAsync(process.execPath, [entry], root, {
        ACTQL_TEST_VALUES_DIRECTORY: localValues,
        ACTQL_TEST_VALUES_EXTENDED_DIRECTORY: localExtendedValues,
        ACTQL_TEST_ACQUIRED_DIRECTORY: localAcquired,
        ACTQL_TEST_REMOTE_ENDPOINT: values.endpoint,
        ACTQL_TEST_VALUES_EXTENDED_ENDPOINT: extendedEndpoint?.toString(),
        ACTQL_TEST_ACQUIRED_ENDPOINT: acquired.endpoint,
        NODE_EXTRA_CA_CERTS: join(root, 'remote.crt'),
      }).catch(error => {
        console.error(`Packed Node Client child ${entry} failed before HTTPS Host cleanup`, error);
        throw error;
      });
      if (!extended) return runMatrix();
      return withPackedAdoptedHost({mode: 'remote', tls, directory: remoteExtendedValues,
        realization: 'source-free-values', observe: observe(remoteExtendedValues),
        onHostCloseError: reportCloseError(remoteExtendedValues)}, expansion => {
        assert(expansion.mode === 'remote');
        return runMatrix(expansion.endpoint);
      });
    }));
  if (!extended) {
    assert.equal(starts, 0, 'cold HTTPS reads do not claim another physical start');
  } else {
    const original: RunReference = JSON.parse(await readFile(join(root, 'acquired-remote-ref.json'), 'utf8'));
    assert.deepEqual(acquiredCleanups.filter(ref => ref.runDefinitionCid === original.runDefinitionCid), [original]);
  }
}
await withMatrix('smoke.mjs', true);
await writeFile(join(root, 'restart.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {connect} from '@actql/node';
import {getSubmissionOutcome} from '@actql/sdk';

async function reopen(options, name, filename, expected, replay) {
  const client = await connect(options);
  try {
    const ref = JSON.parse(readFileSync(filename + '-ref.json', 'utf8'));
    const submissionRef = JSON.parse(readFileSync(filename + '-submission-ref.json', 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const attached = await client.attach(ref);
    assert.deepEqual(attached.ref, ref);
    assert.equal((await attached.status()).status, 'succeeded');
    const rows = await attached.result(name).all();
    assert.deepEqual(name === 'b' ? rows.map(row => row.id).sort() : rows, expected);
    if (replay) {
      const repeated = await client.startSource(readFileSync('values.json', 'utf8'),
        {format: 'json', requestId: 'packed-standard-values'});
      assert.deepEqual(repeated.ref, ref);
      assert.deepEqual(getSubmissionOutcome(repeated).submissionRef, submissionRef);
    }
  } finally {await client.close();}
}
const originalFetch = globalThis.fetch;
globalThis.fetch = () => { throw new Error('NetworkOnLocalRestart'); };
try {
  let starts = 0;
  const authorization = {observe(event) {if (event === 'physical_start_reserved') starts++;}};
  const local = {mode: 'local', owner: 'local', durability: 'durable'};
  await reopen({...local, installation: {directory: process.env.ACTQL_TEST_VALUES_DIRECTORY, authorization}},
    'answer', 'run', [{id: 1}, {id: 2}], true);
  await reopen({...local, installation: {directory: process.env.ACTQL_TEST_ACQUIRED_DIRECTORY, authorization}},
    'b', 'acquired-local', [2, 3, 3]);
  assert.equal(starts, 0, 'cold Local reads do not claim another physical start');
} finally {globalThis.fetch = originalFetch;}
const remote = {mode: 'remote', token: 'fixture-token', durability: 'durable'};
await reopen({...remote, endpoint: process.env.ACTQL_TEST_REMOTE_ENDPOINT},
  'answer', 'remote', [{id: 1}, {id: 2}]);
await reopen({...remote, endpoint: process.env.ACTQL_TEST_ACQUIRED_ENDPOINT},
  'b', 'acquired-remote', [2, 3, 3]);
`);
await withMatrix('restart.mjs', false);
const pendingValues = join(root, 'pending-values');
const cancelledValues = join(root, 'cancelled-values');
for (const directory of [pendingValues, cancelledValues]) {
  await openNativeGraphSourceHost({sourceOnly: true, standardResultStore: true, cancelRun: true,
    installation: root, stateDirectory: directory, cases: [{results: {answer: {}}}],
    observeDispatch() {}}, async () => {});
}
await runAsync(process.execPath,
  ['packed-distribution-run-control.mjs', pendingValues, cancelledValues, cancelledAcquired], root,
  {NODE_EXTRA_CA_CERTS: join(root, 'remote.crt')});
const browser = join(root, 'actql-sdk-browser.mjs');
const browserMetadata = join(root, 'actql-sdk-browser-meta.json');
run(join(repository, 'node_modules/.bin/esbuild'), [
  join(root, 'node_modules/@actql/sdk/index.mjs'),
  '--bundle', '--platform=browser', '--format=esm', '--target=es2022',
  `--outfile=${browser}`, `--metafile=${browserMetadata}`,
], root);
const metadata = JSON.parse(await readFile(browserMetadata, 'utf8'));
assertRemoteBrowserDependencyBoundary(metadata);
await writeFile(join(root, 'browser-smoke.mjs'), `
import assert from 'node:assert/strict';
globalThis.fetch = async () => { throw new Error('NetworkOnImport'); };
const {connect} = await import('./actql-sdk-browser.mjs');
let calls = 0;
globalThis.fetch = async () => {
  calls++;
  return Response.json({version: 'actql-client-host/0.1', mode: 'remote',
    owner: 'remote', durability: 'volatile', scopeRef: 'browser-scope',
    capabilities: [], limits: {maxReadWireBytes: 1024,
      maxRowWireBytes: 512, maxRowRetainedValueBytes: 512,
      maxRetainedValueBytes: 1024, maxRows: 10, maxBatchRows: 10,
      maxBatchRetainedValueBytes: 1024}});
};
const client = await connect({mode: 'remote',
  endpoint: 'https://remote.example/', token: 'fixture-token'});
assert.equal(client.profile.mode, 'remote');
assert.equal(calls, 1);
client.close();
`);
run(process.execPath, ['browser-smoke.mjs'], root);
console.log('packed Node and browser Client smoke passed');
// The smoke and restart Host processes exited and the in-process Host is
// closed.
scratch.passed();
