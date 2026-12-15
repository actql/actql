import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFileSync, readdirSync} from 'node:fs';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join, relative} from 'node:path';
import {fileURLToPath} from 'node:url';
import {sdkRuntimePackage} from './build-sdk-package.mjs';
import {machineCid} from './actql-spec-family.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {packedClientPackage, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {initialControlPackage, selectedInitialControlReceiver,
  initialControlInputReader, initialControlImageReader, linkInitialControlReceiver}
  from './client-bridge-mirrors.mjs';
import {runFocusedTests} from './test-execution.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// The installation and states of this run; removed after it passed.
const scratch = await createOwnedScratch({parent: build,
  prefix: 'packed-local-assets-', label: 'packed Local Host assets',
  digests: () => readdirSync(root).filter(name => name.endsWith('.tgz'))
    .sort()});
const root: string = scratch.path;
const environment = {...process.env,
  npm_config_cache: join(build, 'npm-cache')};

function run(command: string, args: string[], cwd: string) {
  const result = spawnSync(command, args, {cwd, env: environment,
    encoding: 'utf8', timeout: command === 'npm' && args[0] === 'pack' ? 180000 : 30000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

const artifacts = [];
for (const name of ['client-wire', 'sdk', 'local-node']) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
  artifacts.push(join(root, `actql-${name}-0.0.0-development.tgz`));
}
await writeFile(join(root, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', ...artifacts,
  await pinnedDuckDBPackage(repository)], root);
const moduleRoot = join(root, 'node_modules/@actql/local-node');
// The hosted consumer may have the packed artifact without its producer's build tree.
run('moon', ['build', '--target', 'js', '--release', '--frozen', 'src/' + initialControlPackage], repository);
const startupSource = join(build, 'js/release/build', initialControlPackage, initialControlPackage + '.js');
for (const receiver of [selectedInitialControlReceiver, initialControlInputReader, initialControlImageReader]) {
  assert.deepEqual(await readFile(join(moduleRoot, receiver)),
    linkInitialControlReceiver(readFileSync(join(repository, receiver)), startupSource),
    `the installed receiver ${receiver} contains the exact linked MoonBit policy`);
}
for (const name of localNodePackageInputs(repository).runtimeFiles) {
  assert((await readFile(join(moduleRoot, '_build/js/release/build',
    name))).byteLength > 0);
}
for (const name of ['values.json', 'values.environment.json']) {
  await writeFile(join(root, name), await readFile(join(repository,
    'packages/sdk/fixtures', name)));
}
for (const name of ['program.json', 'parameters.json']) {
  await writeFile(join(root, name), await readFile(join(repository,
    'adapters/connectors/duckdb/node/examples', name)));
}
const catalogSource = await readFile(join(repository,
  'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
const catalog = catalogSource.slice(catalogSource.indexOf(
  'fn query_amount_nullable_catalog')).match(
  /query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")\s*,\s*expected="([^"]+)"/u);
assert(catalog);
const sourceEnvironment: Record<string, unknown> = JSON.parse(JSON.parse(catalog[1]));
const sourceSelector = {source_ref: 'connector://crm/main/r#v',
  source_contract_cid:
    'sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3',
  source_view_contract_cid:
    'sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3',
  read_mode: 'snapshot'};
sourceEnvironment.schema_snapshots = [{...sourceSelector,
  output_carrier: 'relation',
  carrier_schema_contract_cid:
    'sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4',
  source_data_policy_cid:
    'sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf',
  data_classification: 'unknown'}];
sourceEnvironment.connector_capabilities = [{...sourceSelector,
  capability_contract_cids: [
    'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3'],
}];
delete sourceEnvironment.evidence_bundle_cid;
sourceEnvironment.evidence_bundle_cid = machineCid(sourceEnvironment);
await writeFile(join(root, 'source.environment.json'),
  canonicalText(sourceEnvironment));
await writeFile(join(root, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
globalThis.fetch = () => { throw new Error('NetworkOnPackedLocalRun'); };
assert.throws(() => import.meta.resolve('@actql/local-node/effect-run'),
  {code: 'ERR_PACKAGE_PATH_NOT_EXPORTED'});
for (const path of [
  'host-node/client-request-journal.mjs', 'host-node/client-request-journal-records.mjs',
  'host-node/client-request-journal-submission-originals.mjs', 'host-node/client-request-journal-attempts.mjs',
  'host-node/sqlite-checkpoint-journal.mjs', 'host-node/sqlite-checkpoint-journal-storage.mjs',
  'host-node/sqlite-checkpoint-journal-wire.mjs', 'host-node/sqlite-checkpoint-journal-close.mjs',
  'host-node/client-run-start.mjs',
  'host-node/sqlite-effect-ledger.mjs', 'host-node/sqlite-effect-ledger-reads.mjs',
  'host-node/sqlite-effect-ledger-storage.mjs', 'host-node/effect-ledger.mjs',
  'host-node/effect-ledger-evidence.mjs', 'host-node/effect-physical-dispatch.mjs',
  'store-local/publication-store.mjs',
  'store-local/delivery-attempt-index.mjs',
]) {
  assert.equal(existsSync('./node_modules/@actql/local-node/adapters/' + path), false, path);
}
const {checked} = await import('./node_modules/@actql/local-node/adapters/' +
  'host-common/runtime-result.mjs');
const owner = await import('@actql/local-node/runtime');
assert.equal(typeof owner.clientProgramPrepareEffectFree, 'function');
assert.equal(typeof owner.clientProgramOpenSourceFreeLocalHost, 'function');
const host = await import('./node_modules/@actql/local-node/adapters/' +
  'host-node/entry.mjs');
assert.equal(typeof host.runPublishedCapturedStrategy, 'function');
const ingress = await import('./node_modules/@actql/local-node/adapters/' +
  'host-node/in-process-client.mjs');
assert.equal(typeof ingress.createNodeInProcessClientHost, 'function');
const prefix = './node_modules/@actql/local-node/';
const wire = readFileSync('values.environment.json', 'utf8').trimEnd();
const environment = owner.clientProgramCheckEnvironment(wire,
  JSON.parse(wire).evidence_bundle_cid,
  false, false, true, false, false, false, false);
assert(environment);
const prepared = owner.clientProgramPrepareEffectFree(
  readFileSync('values.json', 'utf8'), 'json', environment);
assert(prepared);
const registryWire = readFileSync(prefix +
  'spec/dependencies/aoa-pipeline-registry.json', 'utf8');
const contract = JSON.parse(readFileSync(prefix +
  'spec/contracts/actql-aoa.json', 'utf8'));
const values = JSON.stringify(contract.execution_contracts['REL.values']);
const fragment = JSON.stringify(contract.execution_contracts[
  'ACTQL.expression_fragment/0.1']);
const ordered = JSON.stringify(contract.execution_contracts['REL.derive.ordered']);
const registry = checked(owner.clientPrepareInstalledSequenceContracts(
  registryWire, values, fragment, ordered));
const setup = owner.clientProgramOpenSourceFreeLocalHost(
  prepared, registry, values, 1n, 0n, 0n, 0n);
assert(setup);
const executed = await host.runCapturedStrategy(setup);
try {
  assert.equal(executed.status, 'host-tasks-completed');
  assert.deepEqual(executed.resultInventory.map(value => value.name),
    ['answer']);
  assert.equal(executed.completed[0].outputRows, 2);
} finally { await executed.close(); }
const {DuckDBInstance} = createRequire(new URL(
  './node_modules/@actql/local-node/package.json', import.meta.url))(
  '@duckdb/node-api');
const database = await DuckDBInstance.create('./source.duckdb');
const connection = await database.connect();
try {
  await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
  await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),'
    + '(2,20),(3,30)');
} finally {
  connection.closeSync();
  database.closeSync();
}
const sourceWire = readFileSync('source.environment.json', 'utf8');
const sourceEnvironment = owner.clientProgramCheckEnvironment(sourceWire,
  JSON.parse(sourceWire).evidence_bundle_cid,
  false, false, true, false, false, false, false);
assert(sourceEnvironment);
const preparedSource = owner.clientProgramPreparationReady(
  owner.clientProgramPrepareEffectFreeWithParameters(
    readFileSync('program.json', 'utf8'), 'json', sourceEnvironment,
    readFileSync('parameters.json', 'utf8')));
assert(preparedSource);
const physical = await import('./node_modules/@actql/local-node/adapters/' +
  'host-node/captured-duckdb-source.mjs');
const account = await import('./node_modules/@actql/local-node/adapters/' +
  'host-node/local-account-config.mjs');
const databasePath = new URL('./source.duckdb', import.meta.url).pathname;
const authorization = await account.createLocalAuthorizationGate({
  accountConfiguration: account.sourceReadAccountConfiguration({
    connection: 'local-database', resource: databasePath,
  }),
  principal: 'local-user',
});
const captured = await physical.openCapturedDuckDBSource({
  moon: owner, preparedProgram: preparedSource, registry, values,
  fragment, ordered,
  database: databasePath,
  sourceAccess: {authorization, connection: 'local-database',
    resource: databasePath, sourceRef: 'connector://crm/main/r#v'},
  schema: 'main', table: 'records',
  acquisitionPlanning: {policy: 'priority',
    priority: ['nativeQuery', 'broadQuery']},
  transportLimits: {maxRows: 100, maxCells: 1000,
    maxTransportBytes: 100000, maxSqlBytes: 10000,
    maxParameters: 10, maxColumns: 10,
    memoryBytes: 128 * 1024 * 1024, threads: 1},
});
try {
  assert.equal(captured.acquisition.selection.selectedCandidate, 'nativeQuery');
  assert.equal(captured.checkedSource.sourceRef,
    'connector://crm/main/r#v');
  assert.equal(captured.checkedSource.sourceContractCid,
    'sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3');
  assert.match(captured.checkedSource.requirementCid,
    /^sha256:[0-9a-f]{64}$/u);
  assert.equal(owner.clientProgramCapturedSourceRowCount(
    captured.identity), 3);
  const sourceExecution = await host.runCapturedStrategy(captured.setup);
  try {
    assert.equal(sourceExecution.status, 'host-tasks-completed');
    assert.deepEqual(sourceExecution.resultInventory.map(value =>
      value.name), ['b', 'c']);
    assert.deepEqual(sourceExecution.completed.map(value => value.task),
      [1, 2, 3]);
  } finally { await sourceExecution.close(); }
} finally { captured.close(); }
`);
run(process.execPath, ['smoke.mjs'], root);
console.log('packed Local Host source-free and acquired computation passed');
const project = join(root, 'retired-local-format');
await mkdir(project);
await writeFile(join(project, 'actql.config.json'),
  JSON.stringify({version: 'actql-config/0.1', connectors: 'connectors.json'}));
await writeFile(join(project, 'connectors.json'),
  JSON.stringify({version: 'actql-connectors/0.1', connections: {local: {
    connector: 'local', root: './data', tables: {events: {path: 'events', format: 'iceberg'}},
  }}}));
run(process.execPath, ['--input-type=module', '--eval', [
  "import assert from 'node:assert/strict';",
  "import {connect} from '@actql/local-node';",
  "await assert.rejects(connect({mode: 'local', owner: 'local', installation: {directory: '.actql'}}),",
  "  {code: 'LocalIcebergUnsupported'});",
].join('\n')], project);
console.log('packed Local project rejects Iceberg during connect');
// Use the normal installation's public runtime entry and its original assets.
// The declaration tests pass this one namespace to every nominal consumer.
// These tests also import SDK source. Lend it the runtime from this same pack.
for (const file of sdkRuntimePackage.files) {
  await copyFile(join(root, 'node_modules/@actql/sdk', relative('packages/sdk', file)),
    join(repository, file));
}
const installedCommon = createRequire(join(root, 'package.json'))
  .resolve('@actql/local-node/runtime');
assert.equal(runFocusedTests('node', [
  'adapters/host-node/installed-project-mock.actual.test.mjs',
], {cwd: repository, env: {...environment,
  ACTQL_TEST_PROJECT_COMMON_RUNTIME: installedCommon},
  timeout: 30000, requireAllPassed: true}), 0,
  'packed installed Mock declaration tests failed');
// The smoke closed its Hosts and ran to completion through spawnSync.
scratch.passed();
