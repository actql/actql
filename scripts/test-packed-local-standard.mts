import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdir, readFile, readdir, realpath, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from './owned-scratch.mjs';
import {packedClientPackage, packedNpmCache} from './packed-client-packages.mjs';
import {auditPackedPackages} from './packed-package-boundaries.mjs';
import {prepareShortQueryInstallations, stageShortQueryFixtures} from './packed-fixture-support.mjs';
import {inspectInstalledConnectorBins} from './installed-connector-bin.mjs';
import {lockedClientDuckDB, lockedClientTransport} from './prepare-packed-client-install-cache.mjs';

import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';
import {mockInferItemCases} from './fixtures/mock-infer-item-capacity.mjs';

type InstalledManifest = NonNullable<Parameters<typeof inspectInstalledConnectorBins>[1]> & {
  dependencies: Record<string, string>; peerDependencies?: Record<string, unknown>;
  peerDependenciesMeta?: Record<string, {optional?: boolean}>};

const repository = fileURLToPath(new URL('../', import.meta.url));
const names = ['client-wire', 'sdk', 'local-node', 'node'];
const scratch = await createOwnedScratch({parent: tmpdir(),
  prefix: 'actql-packed-local-', label: 'standard packed Local',
  digests: () => names.map(name => `actql-${name}-0.0.0-development.tgz`)});
const root = scratch.path;
const environment: NodeJS.ProcessEnv = {...process.env, npm_config_cache: packedNpmCache(root)};
delete environment.NODE_PATH;
delete environment.ACTQL_LOCAL_SOURCE_PROFILE;
delete environment.ACTQL_LOCAL_EFFECT_PROFILE;
function run(command: string, args: readonly string[], cwd = root, env = environment) {
  const result = spawnSync(command, args, {cwd, env,
    encoding: 'utf8', timeout: command === 'npm' ? 180_000 : 60_000});
  assert.equal(result.status, 0, `${command} ${args.join(' ')}\n${result.stdout}\n${result.stderr}`);
  return result.stdout;
}
for (const name of names) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
}
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
// Install only the ordinary ActQL tarballs. npm supplies the declared external closure.
console.log(run('npm', ['install', '--ignore-scripts', '--no-save', '--no-audit',
  '--no-fund', ...names.map(name => join(root, `actql-${name}-0.0.0-development.tgz`))]));
const modules = await realpath(join(root, 'node_modules'));
const local = join(modules, '@actql/local-node');
const manifest = JSON.parse(await readFile(join(local, 'package.json'), 'utf8')) as InstalledManifest;
const rootLock = JSON.parse(await readFile(join(repository, 'package-lock.json'), 'utf8'));
const transport = lockedClientTransport(manifest, rootLock);
const installedTransport = JSON.parse(await readFile(join(modules, 'undici/package.json'), 'utf8'));
const installedLock = JSON.parse(await readFile(join(modules, '.package-lock.json'), 'utf8'));
assert.equal(installedTransport.name, 'undici');
assert.equal(installedTransport.version, manifest.dependencies.undici);
assert.equal(installedLock.packages['node_modules/undici'].integrity, transport.integrity);

// npm chooses the optional archive for the consumer's libc. Verify the binding
// the installed driver loads, along with all of its mandatory dependencies.
const require = createRequire(join(local, 'package.json'));
const {DuckDBInstance} = require('@duckdb/node-api') as typeof import('@duckdb/node-api');
const duckdb = lockedClientDuckDB(manifest, rootLock);
const platformBindings = duckdb.filter(({name}) => name.startsWith('@duckdb/node-bindings-'));
const driver = require.cache[require.resolve('@duckdb/node-bindings')];
const binding = platformBindings.find(({name}) =>
  driver?.children.some(child => child.filename === join(modules, name, 'duckdb.node')));
assert.ok(binding, 'The installed DuckDB driver must load a locked platform binding');
for (const dependency of duckdb.filter(item => item === binding || !platformBindings.includes(item))) {
  const installed = installedLock.packages[`node_modules/${dependency.name}`];
  assert.equal(installed?.version, dependency.version);
  assert.equal(installed?.integrity, dependency.integrity);
}
assert.deepEqual((await readdir(modules)).filter(name =>
  name !== '.package-lock.json').sort(), ['@actql', '@duckdb', 'detect-libc', 'undici']);
assert.equal((await inspectInstalledConnectorBins(modules, manifest)).length, 0);
assert.equal(manifest.peerDependencies?.['@duckdb/node-api'], undefined);
assert.equal(manifest.peerDependenciesMeta?.['@duckdb/node-api'], undefined);
// No consumer install argument names DuckDB. The native transport must still run.
const instance = await DuckDBInstance.create(':memory:');
const connection = await instance.connect();
try {
  assert.deepEqual((await connection.runAndReadAll('SELECT 7 AS id')).getRowObjects(), [{id: 7}]);
} finally {
  connection.closeSync();
  instance.closeSync();
}
auditPackedPackages(root, names);
await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(root, 'values.json'));
// Test connector selection through the same Native-adopted installations as
// the production runtime. Unselected DuckDB stays unloaded in the consumer.
const {writeFiniteValuesOperatorFixture} = await import('./test-native-local-source-result.mjs');
const {adoptNativeLocalForTest} = await import('./fixtures/native-local-adoption.mjs');
const runtime = join(local, '_build/local-runtime');
const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
const connectorRoots = join(root, 'connector-table-hosts');
await mkdir(connectorRoots, {mode: 0o700});
for (const directory of [join(root, 'state'), ...['first', 'other', 'empty', 'http'].map(name => join(connectorRoots, name))]) {
  const configurationDirectory = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime,
    artifact, directory, resultName: 'answer'});
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment});
}
for (const name of ['packed-connector-table.mjs', 'installed-connector-table-acceptance.mjs']) {
  await copyFile(join(repository, 'scripts/fixtures', name), join(root, name));
}
const connectorOutput = run(process.execPath, ['packed-connector-table.mjs']);
assert.match(connectorOutput, /PACKED_CONNECTOR_TABLE/);
console.log(connectorOutput.trimEnd());
await copyFile(join(repository, 'scripts/fixtures/packed-local-standard.mjs'),
  join(root, 'acceptance.mjs'));
const mockTemplate = projectTemplateFiles('churn-risk-mock');
const mockInferProject = join(root, 'source-infer-mock');
const namedProject = join(root, 'named-infer-mock');
const namedHome = join(namedProject, 'home');
await mkdir(namedHome, {recursive: true, mode: 0o700});
const mockInferHome = join(mockInferProject, 'home');
const mockEffectProject = join(root, 'effect-mock');
const mockEffectHome = join(mockEffectProject, 'home');
await mkdir(mockInferHome, {recursive: true, mode: 0o700});
await mkdir(mockEffectHome, {recursive: true, mode: 0o700});
const mockResultProject = join(root, 'large-result-mock');
const mockResultHome = join(mockResultProject, 'home');
await mkdir(mockResultHome, {recursive: true, mode: 0o700});
for (const [name, contents] of Object.entries(mockTemplate)) {
  const path = join(root, 'source-mock', name);
  await mkdir(dirname(path), {recursive: true});
  await writeFile(path, contents, {flag: 'wx'});
  for (const project of [mockInferProject, mockEffectProject, mockResultProject, namedProject]) {
    const projectPath = join(project, name);
    await mkdir(dirname(projectPath), {recursive: true});
    await writeFile(projectPath, contents, {flag: 'wx', mode: 0o600});
  }
}
const mockInferFixture = join(root, 'packed-mock-project-infer.mjs');
await copyFile(join(repository, 'scripts/fixtures', 'packed-mock-project-infer.mjs'), mockInferFixture);
const mockInferEnvironment: NodeJS.ProcessEnv = {...environment, HOME: mockInferHome};
delete mockInferEnvironment.NODE_OPTIONS;
delete mockInferEnvironment.ACTQL_LOCAL_STATE_DIR;
delete mockInferEnvironment.OPENAI_API_KEY;
delete mockInferEnvironment.OPENAI_BASE_URL;
for (const phase of ['fresh', 'cold', 'edited', 'cold-edited']) {
  console.log(run(process.execPath, [mockInferFixture, phase], mockInferProject, mockInferEnvironment).trimEnd());
}
const itemCapacityFixture = join(root, 'packed-mock-infer-item-capacity.mjs');
for (const name of ['mock-infer-item-capacity.mjs', 'packed-mock-infer-item-capacity.mjs']) {
  await copyFile(join(repository, 'scripts/fixtures', name), join(root, name));
}
for (const testCase of mockInferItemCases) {
  const project = join(root, 'mock-items-' + testCase.name);
  const home = join(project, 'home');
  await mkdir(home, {recursive: true, mode: 0o700});
  for (const [name, contents] of Object.entries(mockTemplate)) {
    const path = join(project, name);
    await mkdir(dirname(path), {recursive: true});
    await writeFile(path, contents, {flag: 'wx', mode: 0o600});
  }
  for (const phase of ['fresh', 'cold']) {
    console.log(run(process.execPath, [itemCapacityFixture, phase, testCase.name], project,
      {...mockInferEnvironment, HOME: home}).trimEnd());
  }
}
const namedFixture = join(root, 'packed-named-infer-evidence.mjs');
await copyFile(join(repository, 'scripts/fixtures', 'packed-named-infer-evidence.mjs'), namedFixture);
for (const phase of ['named', 'cold-named']) {
  console.log(run(process.execPath, [namedFixture, phase], namedProject, {...mockInferEnvironment, HOME: namedHome}).trimEnd());
}
const mockEffectFixture = join(root, 'packed-mock-project-effect.mjs');
await copyFile(join(repository, 'scripts/fixtures', 'packed-mock-project-effect.mjs'), mockEffectFixture);
for (const phase of ['fresh', 'cold']) {
  console.log(run(process.execPath, [mockEffectFixture, phase],
    mockEffectProject, {...mockInferEnvironment, HOME: mockEffectHome}).trimEnd());
}
const mockCancelFixture = 'packed-mock-cancel-reuse.mjs';
for (const fixture of [mockCancelFixture, 'work-observation.fixture.mjs']) {
  await copyFile(join(repository, 'adapters/host-node/fixtures', fixture), join(root, fixture));
}
for (const template of ['churn-risk-mock', 'deal-review-mock'] as const) {
  const project = join(root, `cancel-reuse-${template}`);
  const home = join(project, 'home');
  await mkdir(home, {recursive: true, mode: 0o700});
  for (const [name, contents] of Object.entries(projectTemplateFiles(template))) {
    const path = join(project, name);
    await mkdir(dirname(path), {recursive: true});
    await writeFile(path, contents, {flag: 'wx', mode: 0o600});
  }
  console.log(run(process.execPath, [join(root, mockCancelFixture), template],
    project, {...mockInferEnvironment, HOME: home}).trimEnd());
}
for (const fixture of ['large-default-result.mjs', 'packed-mock-large-default-result.mjs']) {
  await copyFile(join(repository, 'scripts/fixtures', fixture), join(root, fixture));
}
for (const phase of ['fresh', 'cold']) {
  console.log(run(process.execPath, [join(root, 'packed-mock-large-default-result.mjs'), phase],
    mockResultProject, {...mockInferEnvironment, HOME: mockResultHome}).trimEnd());
}
console.log(run(process.execPath, ['acceptance.mjs', 'initial']).trimEnd());
console.log(run(process.execPath, ['acceptance.mjs', 'restart']).trimEnd());
for (const fixture of ['sealed-result-replay.mjs', 'packed-sealed-result-replay.mjs']) {
  await copyFile(join(repository, 'scripts', 'fixtures', fixture), join(root, fixture));
}
console.log(run(process.execPath, ['packed-sealed-result-replay.mjs', 'save']).trimEnd());
console.log(run(process.execPath, ['packed-sealed-result-replay.mjs', 'cold']).trimEnd());
await stageShortQueryFixtures({repository, destination: root});
await copyFile(join(repository, 'scripts/fixtures/packed-short-queries.typecheck.mts'),
  join(root, 'short-queries.typecheck.mts'));
// Reuse the pinned compiler, but resolve public imports from the isolated
// consumer. No schema dependency is installed just to make declarations work.
console.log(run(process.execPath, [join(repository, 'node_modules/typescript/bin/tsc'),
  '--strict', '--target', 'ES2022', '--module', 'NodeNext',
  '--moduleResolution', 'NodeNext', '--noEmit', '--types', 'node',
  '--typeRoots', join(repository, 'node_modules/@types'), 'short-queries.typecheck.mts']).trimEnd());
run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1']);
environment.NODE_EXTRA_CA_CERTS = join(root, 'remote.crt');
await prepareShortQueryInstallations(root, environment);
console.log(run(process.execPath, ['short-queries.mjs']).trimEnd());
scratch.passed();
