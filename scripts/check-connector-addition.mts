// Prove an implementation addition in an isolated tree, not by inferring
// extensibility from names or a successful test against an already-built core.
import assert from 'node:assert/strict';
import {cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync, symlinkSync} from 'node:fs';
import {dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {assertTestExecution, nodeTestArguments, parseTestExecution} from './test-execution.mjs';
import {buildNodeDirectoryNative} from './build-node-directory-native.mjs';
import {linkedMoonJsSource} from './build-sdk-package.mjs';
import {checkComputeAssembly} from './connector-compute-bundles.mjs';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
import {checkNodeAssembly} from './connector-node-bundles.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';
import {stagePreparedMoonDependencies} from './fixtures/prepared-moon-dependencies.mjs';
import {nativeCoreCCompiler} from './native-core-c-compiler.mjs';
import {ordinaryNativeSqlitePreparation} from './native-core-pinned-sqlite.mjs';
import {assertClientWireDependency} from
  './connector-addition-wire-dependency.mjs';
import {
  assertConnectorAdditionHostSource, connectorAdditionNativeSourcePaths, copyConnectorAdditionHostSource,
} from
  './connector-addition-source.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const args = process.argv.slice(2);
assert(new Set(args).size === args.length && args.every(arg => arg === '--rest-only' || arg === '--public-rest'),
  'Expected --rest-only and/or --public-rest');
const restOnly = args.includes('--rest-only');
const publicRest = args.includes('--public-rest');
const consumer = process.env.ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER;
assert(!publicRest || consumer, 'Select the installed CLI and SDK assembled with the sample_http definition');
const git = (args: readonly string[]) => {
  const result = spawnSync('git', args, {cwd: root, encoding: 'utf8'});
  if (result.error || result.status !== 0) throw result.error ?? new Error('Cannot identify source revision');
  return result.stdout.trim();
};
const sourceHead = git(['rev-parse', 'HEAD']);
const sourcePaths = ['src', 'adapters', 'scripts', 'packages/client-wire', 'packages/sdk',
  'packages/sqlite-binding', 'moon.mod', ...connectorAdditionNativeSourcePaths];
if (git(['status', '--porcelain', '--', ...sourcePaths])) {
  throw new Error('Commit product sources and assembly checks before the connector-addition check');
}
mkdirSync(join(root, '.artifacts'), {recursive: true});
const isolated = mkdtempSync(join(root, '.artifacts',
  'connector-addition-'));
const artifactDirectory = process.env.ACTQL_CONNECTOR_ADDITION_ARTIFACTS;
if (artifactDirectory) process.on('exit', code => {
  mkdirSync(artifactDirectory, {recursive:true});
  for (const file of readdirSync(isolated)) {
    if (/\.(?:log|json)$/.test(file)) cpSync(join(isolated,file),join(artifactDirectory,file));
  }
  writeFileSync(join(artifactDirectory,'execution.json'),JSON.stringify({sourceHead,exitCode:code,
    platform:process.platform,arch:process.arch,node:process.version},null,2)+'\n');
});
const allowed = (path: string) => path.startsWith('src/connectors/reference_compute/') ||
  path.startsWith('src/connectors_builtin/') || path.startsWith('src/connectors_builtin_node/') ||
  path.startsWith('src/query_integration/') || path.startsWith('src/connector_conformance/') ||
  path.startsWith('src/connectors/duckdb/conformance/') || path.startsWith('adapters/reference-compute-node/') ||
  path.startsWith('adapters/connectors-builtin/');
// The independent async Workers probe intentionally uses the third connector.
// It is a separate conformance composition, not part of the two-connector
// product baseline. Keep the Local-only Workers assembly in that baseline.
const omitted = new Set(['connectors_builtin', 'connectors_builtin_node',
  'connectors_builtin_node_rela',
  'query_integration', 'connector_conformance',
  'workers_conformance', 'node_host_conformance', 'connectors_workers_async', 'connectors_workers_async_bridge']);
cpSync(join(root, 'moon.mod'), join(isolated, 'moon.mod'));
const dependencies = stagePreparedMoonDependencies(root, isolated, join(isolated, '.mooncakes'));
const binding = dependencies.find(({namespace}) => namespace === 'actql/sqlite_binding');
assert(binding);
writeFileSync(join(isolated, 'moon.work'), `members = ${JSON.stringify(['.', relative(isolated, binding.root)])}\n`);
cpSync(join(root, 'scripts/templates'), join(isolated, 'scripts/templates'), {recursive:true});
// The native link driver's archiver companion, resolved next to it.
for (const tool of ['native-cxx-link-driver.sh', 'native-sqlite-link-driver.sh', 'ar']) {
  cpSync(join(root, 'scripts', tool), join(isolated, 'scripts', tool));
}
// The standard Host's Graph oracle and the original runtime preparation it uses.
const nodeFixturePaths = ['scripts/fixtures/graph-delta-application.mjs',
  'scripts/check-canonical-json.mjs', 'scripts/build-sdk-package.mjs', 'scripts/stage-node-runtime.mjs'];
const publicRestFixture = 'scripts/fixtures/independent-rest/project-connection.test.mjs';
if (publicRest) nodeFixturePaths.push(publicRestFixture, 'scripts/owned-scratch.mjs');
for (const path of nodeFixturePaths) {
  mkdirSync(dirname(join(isolated, path)), {recursive: true});
  cpSync(join(root, path), join(isolated, path));
}
cpSync(join(root, 'adapters'), join(isolated, 'adapters'), {recursive:true,
  filter: path => !path.includes('/node_modules') && !path.includes('/reference-compute-node') && !path.includes('/connectors-builtin'),
});
symlinkSync(join(root, 'adapters/connectors/duckdb/node/node_modules'), join(isolated, 'adapters/connectors/duckdb/node/node_modules'), 'dir');
cpSync(join(root, 'spec'), join(isolated, 'spec'), {recursive:true});
assertClientWireDependency(root);
mkdirSync(join(isolated, 'packages'), {recursive: true});
cpSync(join(root, 'packages/client-wire'),
  join(isolated, 'packages/client-wire'), {recursive: true});
cpSync(join(root, 'packages/sdk'),
  join(isolated, 'packages/sdk'), {recursive: true,
    filter: path => !path.includes('/node_modules')});
assertClientWireDependency(isolated);
mkdirSync(join(isolated, 'node_modules/@actql'), {recursive: true});
symlinkSync(join(isolated, 'packages/client-wire'),
  join(isolated, 'node_modules/@actql/client-wire'), 'dir');
const sdkRequire = createRequire(join(isolated, 'packages/sdk/index.mjs'));
if (realpathSync(sdkRequire.resolve('@actql/client-wire')) !==
    realpathSync(join(isolated, 'packages/client-wire/index.mjs'))) {
  throw new Error('ForeignClientWireDependency');
}
// Host module-graph resolution imports these inputs before the isolated
// assembly regenerates the table from its selected manifests.
const installationTable = 'adapters/connectors-builtin/installations.generated.mjs';
mkdirSync(dirname(join(isolated, installationTable)), {recursive: true});
cpSync(join(root, installationTable), join(isolated, installationTable));
mkdirSync(join(isolated, 'vendor/duckdb'), {recursive:true});
cpSync(join(root, 'vendor/duckdb/2.0.1'), join(isolated, 'vendor/duckdb/2.0.1'), {
  recursive: true,
});
mkdirSync(join(isolated, 'vendor/cpp-httplib'), {recursive: true});
cpSync(join(root, 'vendor/cpp-httplib/0.56.0'),
  join(isolated, 'vendor/cpp-httplib/0.56.0'), {recursive: true});
mkdirSync(join(isolated, 'src'));
for (const name of readdirSync(join(root, 'src'))) {
  if (omitted.has(name)) continue;
  if (name === 'connectors') {
    mkdirSync(join(isolated, 'src/connectors'));
    for (const connector of readdirSync(join(root, 'src/connectors'))) {
      if (connector === 'reference_compute') continue;
      cpSync(join(root, 'src/connectors', connector),
        join(isolated, 'src/connectors', connector), {
          recursive: true,
          filter: path => connector !== 'duckdb' ||
            !path.includes('/duckdb/conformance'),
        });
    }
  } else {
    cpSync(join(root, 'src', name), join(isolated, 'src', name), {recursive: true});
  }
}
// Rebuild only composition-owned outputs while retaining the common Carrier,
// authorization and complete production Client declaration package. Its
// existing dependency manifests supply the same aliases. A partial bridge
// silently changes common consumers instead of testing connector addition.
const commonHostInputs = copyConnectorAdditionHostSource(root,isolated);

const hash = (data: BinaryLike) => createHash('sha256').update(data).digest('hex');
function inventory(directory: string, prefix = ''): Map<string, string> {
  const result = new Map<string, string>();
  for (const entry of readdirSync(directory, {withFileTypes: true})) {
    if (entry.isSymbolicLink()) continue;
    const name = prefix + entry.name;
    if (entry.isDirectory()) {
      for (const [path, digest] of inventory(join(directory, entry.name), name + '/')) result.set(path, digest);
    } else result.set(name, hash(readFileSync(join(directory, entry.name))));
  }
  return result;
}
function run(label: string, args: readonly string[], executable = 'moon', env = process.env) {
  const testKind = args[0] === 'test' ? 'moon' : args.includes('--test') ? 'node' : null;
  if (testKind === 'node') args = nodeTestArguments(args);
  // Reuse Core CI's pinned Linux Native compiler soft-stack prerequisite.
  // Keep the inherited hard limit; failure aborts before the original exec.
  const nativeCompiler = process.platform === 'linux' && executable === 'moon' &&
    args[0] === 'test' && args[1] === '--target' && args[2] === 'native';
  const compilerProcess = nativeCompiler ? ['bash', '-e', '-c',
    'ulimit -S -s 65536\nexec "$@"', 'actql-native-compiler', executable, ...args] : null;
  console.log(JSON.stringify({phase: label, command: [executable, ...args], isolated,
    ...(compilerProcess ? {compilerProcess} : {})}));
  const result = spawnSync(compilerProcess ? compilerProcess[0] : executable,
    compilerProcess ? compilerProcess.slice(1) : args, {
    cwd: isolated, env, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
  });
  writeFileSync(join(isolated, label + '.log'), (result.stdout ?? '') + (result.stderr ?? ''));
  if (result.error || result.status !== 0) {
    process.stderr.write((result.stdout ?? '') + (result.stderr ?? ''));
    throw result.error ?? new Error(`${label} failed: ${result.status}`);
  }
  if (testKind) assertTestExecution(testKind, executable, args, result);
  const totals = result.stdout.match(/Total tests: [^\n]+/g) ?? [];
  console.log(JSON.stringify({phase: label, success: true, totals}));
  return {stdout: result.stdout, totals};
}

function assembleCompute() {
  const selection = connectorManifestSelection(isolated);
  checkComputeAssembly(isolated, true, {selection});
  return {
    fixed: selection.filter(entry => entry.compute !== undefined).map(entry => entry.name),
    managed: selection.filter(entry => entry.managedCompute).map(entry => entry.name),
  };
}

const baselineCompute = assembleCompute();
assert.deepEqual(baselineCompute.fixed, ['duckdb', 'local'], 'Expected the two fixed Compute implementations');
assert.ok(baselineCompute.managed.includes('llm'), 'Expected the managed LLM declaration in the baseline');
checkNodeAssembly(isolated, true);
assertConnectorAdditionHostSource(isolated,commonHostInputs);
if (existsSync(join(isolated, 'src/connectors/reference_compute'))) throw new Error('Third implementation leaked into baseline');
const restFixture = join(root, 'scripts/fixtures/independent-rest');
const restProbe = 'src/connector_rest_acceptance';
cpSync(join(restFixture, 'test'), join(isolated, restProbe), {recursive: true});
const restRegistryPackage = 'src/connectors_builtin/http_sources';
for (const test of readdirSync(join(root, restRegistryPackage)).filter(name => name.endsWith('_wbtest.mbt'))) {
  cpSync(join(root, restRegistryPackage, test), join(isolated, restRegistryPackage, test));
}
const snapshot = () => new Map<string, string>([...inventory(join(isolated, 'src'), 'src/'),
  ...inventory(join(isolated, 'adapters'), 'adapters/'),
  ...inventory(join(isolated, 'packages/client-wire'), 'packages/client-wire/'),
  ...inventory(join(isolated, 'packages/sdk'), 'packages/sdk/'),
  ...inventory(join(isolated, 'packages/python-local-runtime'), 'packages/python-local-runtime/'),
  ...inventory(join(isolated, 'scripts/templates'), 'scripts/templates/'),
  ...dependencies.flatMap(({root}) => [...inventory(root, relative(isolated, root) + '/')]),
  ...['scripts/native-cxx-link-driver.sh', 'scripts/native-sqlite-link-driver.sh',
    'scripts/ar', ...nodeFixturePaths].map(path =>
    [path, hash(readFileSync(join(isolated, path)))] as const),
]);
if (!restOnly) run('prepare-core-js', ['scripts/build-sdk-package.mjs', '--prepare-core-js'], process.execPath);
if (!restOnly) run('baseline-check', ['check', '--target', 'all', '--deny-warn', '--frozen']);
const before = snapshot();
writeFileSync(join(isolated,'common-before.json'),JSON.stringify(
  Object.fromEntries([...before].filter(([path]) => !allowed(path))),null,2)+'\n');
const restRegistry = [
  join(restRegistryPackage, 'moon.pkg'),
  join(restRegistryPackage, 'registry.generated.mbt'),
];
const addedRestDefinition = 'src/connectors/sample_http/connector.json';
const originalRegistry = restRegistry.map(path => readFileSync(join(isolated, path)));
mkdirSync(dirname(join(isolated, addedRestDefinition)));
cpSync(join(restFixture, 'connector.json'), join(isolated, addedRestDefinition));
try {
  checkNodeAssembly(isolated, true);
  run('rest-native-check', ['check', '--target', 'native', '--deny-warn', '--frozen', restProbe]);
  const {totals} = run('rest-two-pages', ['test', '--target', 'js', '--deny-warn', '--frozen', restProbe,
    join(restRegistryPackage, 'declared_column_layout_wbtest.mbt')]);
  assert.deepEqual(totals, ['Total tests: 2, passed: 2, failed: 0.']);
  const after = snapshot();
  const changed = [...new Set([...before.keys(), ...after.keys()])].filter(path => before.get(path) !== after.get(path)).sort();
  assert.deepEqual(changed, [...restRegistry, addedRestDefinition].sort(), 'REST addition changed common sources');
  assertConnectorAdditionHostSource(isolated, commonHostInputs.filter(({path}) => !restRegistry.includes(path)));
  const publicScore = publicRest ? run('rest-public', ['--test', publicRestFixture], process.execPath, {
    ...process.env, ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER: resolve(consumer!),
  }) : undefined;
  const publicCounts = publicScore && parseTestExecution('node', publicScore.stdout).counts;
  if (publicCounts) {
    assert.equal(publicCounts.tests, 2);
    assert.equal(publicCounts.passed, 2);
  }
  writeFileSync(join(isolated, 'rest-addition.json'), JSON.stringify({sourceHead, changed, totals, publicCounts}, null, 2) + '\n');
} finally {
  rmSync(dirname(join(isolated, addedRestDefinition)), {recursive: true});
  restRegistry.forEach((path, index) => writeFileSync(join(isolated, path), originalRegistry[index]));
}
if (restOnly) process.exit(0);

for (const path of ['src/connectors/reference_compute', 'src/query_integration', 'src/connector_conformance', 'src/connectors/duckdb/conformance', 'adapters/reference-compute-node']) {
  cpSync(join(root, path), join(isolated, path), {recursive: true});
}
const extendedCompute = assembleCompute();
assert.deepEqual(extendedCompute.fixed, [...baselineCompute.fixed, 'reference_compute'],
  'Only the independent fixed Compute implementation may be added');
assert.deepEqual(extendedCompute.managed, baselineCompute.managed, 'Managed Compute declarations must be unchanged');
checkNodeAssembly(isolated, true);
assertConnectorAdditionHostSource(isolated,commonHostInputs);
const after = snapshot();
const changed = [...new Set([...before.keys(), ...after.keys()])].filter(path => before.get(path) !== after.get(path)).sort();
for (const path of changed) if (!allowed(path)) throw new Error(`Common implementation changed: ${path}`);
if (!changed.some(path => path.startsWith('src/connectors/reference_compute/'))) throw new Error('No independent connector added');
run('extended-check', ['check', '--target', 'all', '--deny-warn', '--frozen']);
const tests: Partial<Record<'js' | 'wasm' | 'native' | 'node', string[]>> = {};
const testArgs = ['--frozen', 'src/query_integration/standard_subset_wbtest.mbt'];
for (const target of ['js', 'wasm', 'native'] as const) {
  let env = process.env;
  if (target === 'native') {
    const pinnedSqlite = ordinaryNativeSqlitePreparation(root, isolated, testArgs, env, isolated);
    if (pinnedSqlite) env = {...env, ...nativeCoreCCompiler(isolated, isolated, env, false),
      ACTQL_TEST_NATIVE_CORE_PINNED_SQLITE: pinnedSqlite};
  }
  const {totals} = run('third-' + target, ['test', '--target', target, ...testArgs], 'moon', env);
  tests[target] = totals;
  // The selected file includes both the reference/both-implementation case
  // and the Local-only retention refusal. Require both original cases.
  if (!totals.some(total => total === 'Total tests: 2, passed: 2, failed: 0.')) {
    throw new Error(`Both independent connector cases were not executed on ${target}`);
  }
}
// The operation and authorization runtimes are imported before the test body.
const nodeRuntimeOwners = ['connectors/duckdb/host_node', 'connectors_builtin_node'];
const {stdout} = run('standard-node-runtime',
  ['build', '--target', 'js', '--release', '--frozen', '--output-json',
    ...nodeRuntimeOwners.map(owner => 'src/' + owner)]);
for (const owner of nodeRuntimeOwners) {
  stageNodeRuntime(owner, linkedMoonJsSource(stdout, owner), isolated);
}
// Use the Local Node package output path. MoonBit owns the isolated root's _build/native.
buildNodeDirectoryNative({root: isolated});
tests.node = run('standard-node', ['--test',
  'adapters/connectors/duckdb/node/test/cooperative-source-current.test.mjs',
  'adapters/connectors/duckdb/node/test/cooperative-whole-source.test.mjs'], process.execPath).totals;
assertConnectorAdditionHostSource(isolated, commonHostInputs);
const final = snapshot();
writeFileSync(join(isolated,'common-after.json'),JSON.stringify(
  Object.fromEntries([...final].filter(([path]) => !allowed(path))),null,2)+'\n');
for (const path of new Set([...before.keys(), ...final.keys()])) {
  if (!allowed(path) && final.get(path) !== before.get(path)) throw new Error(`Verification changed common source: ${path}`);
}
if (git(['rev-parse', 'HEAD']) !== sourceHead || git(['status', '--porcelain', '--', ...sourcePaths])) {
  throw new Error('Source state changed during verification; isolated evidence remains available');
}
const report = {
  sourceHead, environment: {platform: process.platform, arch: process.arch, node: process.version},
  isolated, unchangedFiles: [...before.keys()].filter(path => !allowed(path)).length,
  changed, tests,
};
writeFileSync(join(isolated, 'connector-addition.json'), JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify({sourceHead: report.sourceHead, isolated,
  unchangedFiles: report.unchangedFiles, changedFiles: changed.length, tests}));
console.log('Independent connector addition verified; isolated sources and logs retained.');
