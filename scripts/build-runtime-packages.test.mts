import assert from 'node:assert/strict';
import {generatePhysicalEngines} from './connector-host-bundles.mjs';
import {spawnSync} from 'node:child_process';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, unlinkSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test from 'node:test';
import {buildSync} from 'esbuild';
import {parse} from 'yaml';
import {readHostBundles, generateInstallations} from './connector-node-bundles.mjs';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
import {httpEffectBindingReference} from './connector-http-effect-operations.mjs';
import {localModuleGraphInputs} from './adapter-module-graph.mjs';
import {stageCoreJsFixtures} from './build-sdk-package.mjs';
import {finiteRuntimeModules} from '../adapters/workers/artifact.mjs';
// Keep the deferred-initialization regressions in the ordinary cold-pack gate.
import './deferred-function-runtime.test.mjs';
import './runtime-package-pack-json.test.mjs';

import type {TestContext} from 'node:test';

type WorkflowStep = {name?: string; id?: string; run?: string; if?: string; 'continue-on-error'?: unknown};
type Workflow = {jobs: {host: {steps: WorkflowStep[]}}};
type PackageManifest = {scripts: Record<string, string>; files: string[]; exports: Record<string, unknown>};
type FixturePackage = {builder: string; args: string[]; sources: string[]; destination: string; stale: string};
type Call = {command?: string; args?: string[]; cwd?: string; stdio?: string | string[]; root?: string;
  manifests?: string[]; fixtureInterfacesAdmitted?: boolean; originalInterfaceRefusal?: boolean;
  done?: boolean; normalCli?: boolean};
type RunOptions = {fail?: string; stalePayload?: string; wrapper?: string; version?: string;
  additionalProvider?: boolean; refuseInterfaces?: boolean; normalCli?: boolean;
  missingInterfaceOwner?: boolean; jobs?: number; commandEntry?: boolean; temporaryParent?: string; preparedSdk?: boolean};

import {copyPreparedRuntimeLinks, linkedRuntimeFile} from './runtime-package-inputs.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const workspaceSdkSource = '_build/linked-workspace/js/release/build/actql/actql/client_sdk/export/export.js';

test('Core JS fixtures resolve from the generated test directory to the current checkout', t => {
  const checkout = realpathSync(mkdtempSync(join(tmpdir(), 'core-js-fixtures-')));
  t.after(() => rmSync(checkout, {recursive: true, force: true}));
  const backend = join(checkout, '_build', 'linked-workspace', 'js');
  const sdk = join(checkout, workspaceSdkSource);
  mkdirSync(dirname(sdk), {recursive: true});
  writeFileSync(sdk, '');
  const ordinary = 'adapters/host-node/ordinary-node-resource-runtime.cjs';
  for (const directory of ['adapters/host-node', 'scripts', 'spec']) {
    mkdirSync(join(checkout, directory), {recursive: true});
  }
  assert.throws(() => stageCoreJsFixtures(checkout, sdk), /requires the checkout TypeScript emit/u);
  writeFileSync(join(checkout, ordinary), 'module.exports = {};');
  stageCoreJsFixtures(checkout, sdk);
  stageCoreJsFixtures(checkout, sdk);
  const require = createRequire(join(backend, 'debug/test/actql/actql/client_local_host/test.js'));
  assert.equal(require.resolve('../../../../../' + ordinary), join(checkout, ordinary));
  for (const name of ['scripts', 'spec']) assert.equal(realpathSync(join(backend, name)), join(checkout, name));

  const adapters = join(backend, 'adapters');
  unlinkSync(adapters);
  symlinkSync(join(checkout, 'spec'), adapters, 'dir');
  assert.throws(() => stageCoreJsFixtures(checkout, sdk), /Foreign Core JS fixture location/u);
  assert.equal(realpathSync(adapters), join(checkout, 'spec'));
});

test('metadata child regressions use the existing prepared Site gate with a bounded nonzero named selection', () => {
  const pkg = (JSON.parse(readFileSync(join(root, 'package.json'), 'utf8')) as PackageManifest);
  const prepared = pkg.scripts['prepare:remote-site-runtime'];
  const owners = prepared.split(' && ')[0].split(' ');
  assert.deepEqual(owners.slice(0, 2), ['node', 'scripts/stage-node-runtime.mjs']);
  assert(owners.includes('connectors_builtin_node'));
  assert(owners.includes('connectors/hubspot/host_node'));
  const commands = pkg.scripts['test:remote-site-runtime'].split(' && ');
  assert(commands.some(command => command.startsWith('node --test ') &&
    command.includes('adapters/host-node/installed-credential-source-reader.test.mjs')));
  const prefix = 'node scripts/local-checks.mjs test node --timeout-seconds 120 -- --test-name-pattern ';
  const metadataCommands = commands.filter(command => command.startsWith(prefix) &&
    command.includes('adapters/host-node/installed-source-resource-child.test.mjs'));
  assert.equal(metadataCommands.length, 1, 'one intended bounded metadata selection');
  const selection = metadataCommands[0].slice(prefix.length).match(/^'([^']+)' (.+)$/u);
  assert(selection);
  const pattern = new RegExp(selection[1], 'u');
  const controls = {
    'adapters/host-node/installed-source-resource-child.test.mjs': [
      'resource child is bound once under the same reader and joins its own close and retirement',
      'undeclared or foreign resource child credentials refuse before physical send',
      'original Form current failure and callback replacement cannot send another request',
      'returned resource child with no close method cannot supply cleanup acknowledgement',
    ],
  };
  assert.deepEqual(selection[2].split(' '), Object.keys(controls));
  for (const [file, intended] of Object.entries(controls)) {
    const source = readFileSync(join(root, file), 'utf8');
    const named = [...source.matchAll(/\btest\('([^']+)'/gu)].map(value => value[1]);
    assert(intended.length > 0);
    for (const name of intended) assert(named.includes(name) && pattern.test(name), name);
    assert.deepEqual(named.filter(name => pattern.test(name)).sort(), [...intended].sort());
  }
});

const packages: Record<string, FixturePackage> = {
  'run-host-core': {builder: 'build-run-host-core-package', args: ['--runtime-only'],
    sources: ['client_values_host_abi', 'checkpoint_runtime_node'],
    destination: 'packages/run-host-core/dist/client_values_host_abi.js',
    stale: 'StaleRunHostCorePackage'},
  'coordinator-core': {builder: 'build-remote-coordinator-package', args: [],
    sources: ['remote_coordinator_abi'],
    destination: 'packages/coordinator-core/dist/remote_coordinator_abi.js',
    stale: 'StaleRemoteCoordinatorPackage'},
  'transfer-core': {builder: 'build-remote-transfer-package', args: [],
    sources: ['remote_transfer_abi'],
    destination: 'packages/transfer-core/dist/remote_transfer_abi.js',
    stale: 'StaleRemoteTransferPackage'},
  'local-node': {builder: 'build-local-node-assets', args: [],
    sources: ['client_values_host_abi', 'platform_node/local_filesystem',
      'connectors_builtin_node', 'connectors/duckdb/host_node',
      'retained_host_bridge', 'process_host_bridge', 'checkpoint_runtime_node', 'platform_node/sqlite_scope',
      'connectors/calendar/host_node', 'connectors/gcs/host_node',
      'connectors/github/host_node',
      'connectors/hubspot/host_node', 'connectors/notion/host_node',
      'connectors/salesforce/host_node', 'connectors/sheets/host_node',
      'initial_control_bootstrap'],
    destination: 'packages/local-node/_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    stale: 'StaleLocalNodeAsset'},
  sdk: {builder: 'build-sdk-package', args: [], sources: ['client_sdk/export'],
    destination: 'packages/sdk/internal/client-observation.generated.mjs', stale: 'StaleClientSdkPackage'},
};

function put(directory: string, path: string, contents: string | Uint8Array) {
  mkdirSync(dirname(join(directory, path)), {recursive: true});
  writeFileSync(join(directory, path), contents);
}

function run(t: TestContext, requested: readonly string[], {fail, stalePayload, wrapper, version, additionalProvider = false,
  refuseInterfaces = false, normalCli = false, missingInterfaceOwner = false, jobs, commandEntry = false, temporaryParent = tmpdir(),
  preparedSdk = false}: RunOptions = {}) {
  const directory = realpathSync(mkdtempSync(join(temporaryParent, 'runtime-build-check-')));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  mkdirSync(join(directory, 'scripts'));
  function copyInput(path: string) {
    put(directory, path, readFileSync(join(root, path)));
    if (path.endsWith('.mjs')) {
      const authored = path.slice(0, -4) + '.mts';
      if (existsSync(join(root, authored))) put(directory, authored, readFileSync(join(root, authored)));
    }
  }
  // Resolve actual transitive builder imports instead of maintaining a partial
  // helper list. The one deliberately omitted checker is replaced only by the
  // explicit scheduling port below; normal CLI selection must still refuse it.
  const builderModules = localModuleGraphInputs(root, ['scripts/build-runtime-packages.mjs',
    ...Object.values(packages).map(item => `scripts/${item.builder}.mjs`)]);
  assert(builderModules.includes('scripts/check-interface-owners.mjs'));
  for (const path of builderModules) {
    assert.ok(!path.startsWith('../') && !path.startsWith('/'));
    // The unowned fixture publishes plain JS only, with no generated compiler
    // bindings. It has no generator inputs or compiler-interface approvals.
    if (missingInterfaceOwner && path === 'scripts/generate-js-compiler-bindings.mjs') continue;
    if (path !== 'scripts/check-interface-owners.mjs') {
      copyInput(path);
    }
  }
  // Only this distinct negative uses the original real checker; the ordinary
  // scheduling controls keep their explicit port and missing-checker oracle.
  if (missingInterfaceOwner) symlinkSync(join(root, 'scripts/check-interface-owners.mjs'),
    join(directory, 'scripts/check-interface-owners.mjs'));
  copyInput('adapters/host-common/installed-connector-declaration.mjs');
  copyInput('adapters/host-common/http-exchange.mjs');
  copyInput('adapters/host-common/credential-http-reserved.generated.mjs');
  // Retain the actual source and runtime closure for the original scanner and builders.
  for (const path of [...finiteRuntimeModules.filter(path => !path.startsWith('_build/')),
    'adapters/workers/build.mjs', 'adapters/workers/artifact.mjs',
    'adapters/workers/moon-runtime.mjs']) {
    copyInput(path);
  }
  const selection = connectorManifestSelection(root);
  const installations = readHostBundles(root, {selection});
  const declarations = new Map(selection.map(entry => [entry.name, entry]));
  for (const entry of installations) {
    const connector = `src/connectors/${entry.name}`;
    const operationPackages = new Set<string>();
    for (const {handler} of declarations.get(entry.name)?.httpEffectOperations ?? []) {
      if (handler === undefined) continue;
      for (const binding of Object.values(handler.bindings)) {
        operationPackages.add(httpEffectBindingReference(binding, handler.package)!.packageName);
      }
      if (handler.catalogPackage !== undefined) operationPackages.add(handler.catalogPackage);
    }
    for (const path of [`${connector}/connector-bundle.json`,
      ...[...operationPackages].map(pkg => `${connector}/${pkg}/moon.pkg`),
      ...(entry.providerBundle === undefined ? [] : [`src/${entry.providerBundle}/moon.pkg`]),
      ...[entry.source, entry.effect, entry.engine].filter(Boolean).map(role => role!.module), ...entry.assets]) {
      copyInput(path);
    }
  }
  // Implementation inventories now resolve real transitive imports. This
  // scheduling fixture needs their complete source inputs before generation,
  // not only the installation entry file. No provider code is executed here;
  // the independently authored compiled payloads below still test each builder.
  const fixtureGraph = buildSync({
    entryPoints: installations.flatMap(entry => [entry.source, entry.effect, entry.engine]
      .filter(Boolean).map(role => role!.module)),
    bundle: true, packages: 'external', platform: 'node', format: 'esm',
    metafile: true, write: false, absWorkingDir: root,
    outdir: join(root, '_build/runtime-preparation-fixture-graph'),
  });
  for (const path of Object.keys(fixtureGraph.metafile.inputs)) {
    assert.ok(!path.startsWith('../') && !path.startsWith('/'));
    copyInput(path);
  }
  // Package import maps are part of the actual adapter source closure.
  put(directory, 'packages/sdk/package.json',
    readFileSync(join(root, 'packages/sdk/package.json')));
  if (additionalProvider) {
    put(directory, 'src/connectors/third/connector-bundle.json', JSON.stringify({installation: {
      registration: 'third', revision: 'third/0.1', responseHeaders: [],
      providerBundle: 'connectors/third/host_node'},
      acquisition: {node: {profileVersion: 'actql-installed-third-source/0.1',
        module: 'adapters/connectors/third/host/source.mjs',
        exports: {check: 'check', identityParts: 'identity', load: 'load'}}}}));
    put(directory, 'src/connectors/third/host_node/moon.pkg',
      'supported_targets = "js"\npkgtype(kind: "foreign_library")\n');
    put(directory, 'adapters/connectors/third/host/source.mjs',
      'export function check() {}\nexport function identity() {}\nexport function load() {}\n');
    put(directory, '_build/js/release/build/actql/actql/connectors/third/host_node/host_node.js',
      'export const third = "independent-provider-fixture";\n');
  }
  put(directory, 'adapters/connectors-builtin/installations.generated.mjs',
    generateInstallations(readHostBundles(directory),
      join(directory, 'adapters/connectors-builtin/installations.generated.mjs'), directory));
  const engines = 'adapters/connectors-builtin/physical-engines.generated.mjs';
  put(directory, engines, generatePhysicalEngines(readHostBundles(directory), join(directory, engines), directory));
  put(directory, 'scripts/owned-contract-version-legacy.json',
    readFileSync(join(root, 'scripts/owned-contract-version-legacy.json')));
  // Apply the original emit exclusions. The fixture's staged dist is generated too.
  put(directory, '.gitignore', readFileSync(join(root, '.gitignore'), 'utf8') + '\npackages/*/dist/\n');
  const initialized = spawnSync('git', ['init', '--quiet'], {cwd: directory});
  assert.equal(initialized.status, 0);
  // Use the real package builders and installed esbuild; only the MoonBit
  // compiler is replaced with independent tiny compiled-source fixtures.
  symlinkSync(join(root, 'node_modules'), join(directory, 'node_modules'), 'dir');
  if (missingInterfaceOwner) {
    // Independent, valid JS entrances deliberately have no Owner sidecar.
    // The normal checker must refuse them before any compiler or builder.
    for (const name of Object.keys(packages)) {
      put(directory, `packages/${name}/package.json`, JSON.stringify({
        name: `@fixture/${name}`, type: 'module', exports: './fixture-interface.mjs',
      }));
      put(directory, `packages/${name}/fixture-interface.mjs`,
        'export function runtimePreparationInput(value) { return value; }\n');
    }
  }
  for (const [name, item] of Object.entries(packages)) {
    for (const source of item.sources) {
      if (source === 'client_values_host_abi') continue;
      const path = name === 'sdk' ? workspaceSdkSource : `_build/js/release/build/actql/actql/${source}/${source.split('/').at(-1)}.js`;
      put(directory, path,
        `export function payload() { return ${JSON.stringify(version === name
          ? 'actql-fixture/' + ['0', '2'].join('.') : `fixture-${source}`)}; }\n`);
    }
  }
  // Exact audited MoonBit RC1 builtin declaration, with an independent tiny ABI.
  // This fixture tests producer scheduling, not execution conformance.
  put(directory, '_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js',
    `var _M0FPB12random__seed = () => {
  const cryptoObj = globalThis.crypto;
  if (cryptoObj != null && typeof cryptoObj.getRandomValues === "function") {
    try {
      const array = new Uint32Array(1);
      cryptoObj.getRandomValues(array);
      return array[0] | 0; // Convert to signed 32
    } catch (_) {
      // The host refuses Web Crypto here, e.g. Workers at module load
    }
  }
  return Math.floor(Math.random() * 0x100000000) | 0; // Fallback to Math.random
};
function payload() { return ${JSON.stringify(version === 'run-host-core'
    ? 'actql-fixture/' + ['0', '2'].join('.') : 'fixture-client_values_host_abi')}; }
export {payload};\n`);
  const wrappers = {
    'result-access.mjs': ["export {value} from '../../packages/client-wire/index.mjs';\n",
      "export {value} from '@actql/client-wire';\n"],
    'result-delivery.mjs': ['export const delivery = 1;\n', 'export const delivery = 1;\n'],
    'result-delivery-store.mjs': [
      "export const load = () => import('../../_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js');\n",
      "export const load = () => import('./dist/client_values_host_abi.js');\n",
    ],
    'managed-failure.mjs': [readFileSync(join(root, 'adapters/host-common/managed-failure.mjs'), 'utf8'),
      readFileSync(join(root, 'adapters/host-common/managed-failure.mjs'), 'utf8')],
    'publication-action.mjs': [
      'export const action = 1;\nexport const publicationAction = () => action;\n',
      'export const action = 1;\nexport const publicationAction = () => action;\n'],
  };
  for (const [path, [source, tracked]] of Object.entries(wrappers)) {
    put(directory, `adapters/host-common/${path}`, source);
    put(directory, `packages/run-host-core/${path}`, wrapper === path ? 'stale wrapper\n' : tracked);
  }
  let preparedLinkDigest;
  if (preparedSdk) {
    const prior = join(directory, 'prepared-source');
    put(prior, linkedRuntimeFile('client_sdk/export'), readFileSync(join(directory, workspaceSdkSource)));
    preparedLinkDigest = copyPreparedRuntimeLinks(prior, directory, ['client_sdk/export']);
    assert.ok(preparedLinkDigest);
  }
  put(directory, 'driver.mjs', `
import childProcess from 'node:child_process';
import {appendFileSync, writeFileSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
const original = childProcess.execFileSync;
const record = value => appendFileSync('calls.jsonl', JSON.stringify(value) + '\\n');
childProcess.execFileSync = (command, args, options) => {
  if (command === 'git') return original(command, args, options);
  record({command: command === process.execPath ? 'node' : command, args,
    cwd: options.cwd, stdio: options.stdio});
  if (command === 'moon') {
    if (!args.includes('--output-json')) return '';
    return JSON.stringify({$message_type: 'artifact', package: 'actql/actql/client_sdk/export',
      target_backend: 'js', path: options.cwd + ${JSON.stringify(workspaceSdkSource)}});
  }
  if (command === 'python3' && ${JSON.stringify(missingInterfaceOwner)}) return original(command, args, options);
  if (command !== process.execPath) throw new Error('Unexpected subprocess');
  if (args[0] === ${JSON.stringify(fail ? `scripts/${packages[fail].builder}.mjs` : null)} &&
      args.includes('--check')) {
    writeFileSync(${JSON.stringify(fail ? stalePayload ?? packages[fail].destination : '')}, 'stale runtime\\n');
  }
  return original(command, args, options);
};
syncBuiltinESMExports();
const refusal = new Error('Original fixture interface admission refused');
try {
  if (${JSON.stringify(normalCli || missingInterfaceOwner)}) {
    record({normalCli: true});
    process.argv = [process.execPath, 'scripts/build-runtime-packages.mjs',
      ...${JSON.stringify(jobs === undefined ? [] : ['--moon-jobs', String(jobs)])}, ...${JSON.stringify(requested)}];
    await import('./scripts/build-runtime-packages.mjs');
  } else {
    const {prepareRuntimePackages,runRuntimePackageCommand} = await import('./scripts/build-runtime-packages.mjs');
    const prepare = ${JSON.stringify(commandEntry)} ? runRuntimePackageCommand : prepareRuntimePackages;
    await prepare(${JSON.stringify(commandEntry ? [...(jobs === undefined ? [] : ['--moon-jobs', String(jobs)]), ...requested] : requested)}, {
      jobs: ${JSON.stringify(jobs)},
      preparedLinkDigest: ${JSON.stringify(preparedLinkDigest)},
      checkInterfaces: async (root, {manifests}) => {
        record({command: 'fixture-interface-admission', root, manifests});
        await Promise.resolve();
        if (${JSON.stringify(refuseInterfaces)}) throw refusal;
        record({fixtureInterfacesAdmitted: true});
      },
    });
  }
} catch (error) {
  if (${JSON.stringify(refuseInterfaces)}) record({originalInterfaceRefusal: error === refusal});
  throw error;
}
record({done: true});
`);
  const result = spawnSync(process.execPath, ['driver.mjs'], {
    cwd: directory, encoding: 'utf8', timeout: 30000,
  });
  assert.ok(existsSync(join(directory, 'calls.jsonl')),
    result.error?.message ?? result.stderr);
  const calls = readFileSync(join(directory, 'calls.jsonl'), 'utf8').trim().split('\n').map(JSON.parse as unknown as (line: string, index: number, lines: string[]) => Call);
  return {result, calls, directory};
}

function expectedCalls(names: readonly string[], directory: string): Call[] {
  const sdkSource = join(directory, workspaceSdkSource);
  const linksSdk = names.includes('sdk');
  return [{command: 'fixture-interface-admission', root: directory + '/',
    manifests: names.map(name => `packages/${name}/package.json`)},
  {fixtureInterfacesAdmitted: true},
  {command: 'moon', args: ['build', '--target', 'js', '--release',
    ...(linksSdk ? ['--output-json'] : []),
    ...new Set(names.flatMap(name => packages[name].sources.map(source => `src/${source}`)))],
  cwd: directory + '/', stdio: linksSdk ? ['ignore', 'pipe', 'inherit'] : 'inherit'}, ...names.flatMap(name => {
    const item = packages[name];
    const commands = name === 'sdk' ? [['--stage', sdkSource], ['--check', sdkSource]] : [item.args, ['--check']];
    return commands.map(args => ({command: 'node',
      args: [`scripts/${item.builder}.mjs`, ...args], cwd: directory + '/', stdio: 'inherit'}));
  }), {done: true}];
}

test('explicit fixture interface admission is awaited for the physical root and selected manifests', t => {
  const {result, calls, directory} = run(t, ['coordinator-core', 'transfer-core', 'coordinator-core']);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(calls, expectedCalls(['coordinator-core', 'transfer-core'], directory));
  assert.equal(realpathSync(calls[0].root!), directory);
  const bounded=run(t,['coordinator-core','transfer-core'],{jobs:1,commandEntry:true});
  assert.equal(bounded.result.status,0,bounded.result.stderr);
  const compiler=bounded.calls.find(call=>call.command==='moon');
  assert.equal(compiler!.args![compiler!.args!.indexOf('-j')+1],'1');
  assert(compiler!.args!.includes('src/remote_coordinator_abi'));
  assert(compiler!.args!.includes('src/remote_transfer_abi'));
  assert.equal(bounded.calls[0].command,'fixture-interface-admission');
  assert.equal(bounded.calls[1].fixtureInterfacesAdmitted,true);
  assert.equal(bounded.calls.at(-1)!.done,true);
});

test('prepared SDK link keeps interface admission and both prepack asset phases', t => {
  const {result, calls, directory} = run(t, ['sdk'], {preparedSdk: true});
  assert.equal(result.status, 0, result.stderr);
  const selected = join(directory, linkedRuntimeFile('client_sdk/export'));
  assert.deepEqual(calls, [
    ...expectedCalls(['sdk'], directory).slice(0, 2),
    {command: 'node', args: ['scripts/build-sdk-package.mjs', '--stage', selected],
      cwd: directory + '/', stdio: 'inherit'},
    {command: 'node', args: ['scripts/build-sdk-package.mjs', '--check', selected],
      cwd: directory + '/', stdio: 'inherit'},
    {done: true},
  ]);
});

test('original interface refusal prevents every compiler and builder call', t => {
  const {result, calls, directory} = run(t, ['local-node', 'run-host-core'], {refuseInterfaces: true,jobs:1,commandEntry:true});
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Original fixture interface admission refused/u);
  assert.deepEqual(calls, [expectedCalls(['local-node', 'run-host-core'], directory)[0],
    {originalInterfaceRefusal: true}]);
});

test('normal runtime CLI selects its real interface checker instead of fixture admission', t => {
  for(const jobs of [undefined,1]) {
  const {result, calls} = run(t, ['transfer-core'], {normalCli: true,jobs});
  assert.notEqual(result.status, 0);
  // The isolated scheduling fixture deliberately has no real Owner checker
  // or approvals. Normal CLI selection must load that missing dependency.
  assert.match(result.stderr, /ERR_MODULE_NOT_FOUND/u);
  assert.match(result.stderr, /scripts\/check-interface-owners\.mjs/u);
  assert.deepEqual(calls, [{normalCli: true}]);
  }
  const invalid=run(t,['transfer-core'],{normalCli:true,jobs:2});
  assert.notEqual(invalid.result.status,0);
  assert.match(invalid.result.stderr,/requires one selected build slot/u);
  assert.deepEqual(invalid.calls,[{normalCli:true}]);
  for(const requested of [['--moon-jobs'],['--moon-jobs','1','--moon-jobs','1','transfer-core']]) {
    const refused=run(t,requested,{normalCli:true});
    assert.notEqual(refused.result.status,0);
    assert.deepEqual(refused.calls,[{normalCli:true}]);
  }
});

test('runtime preparation preserves physical cwd and output through a symlinked temporary parent', t => {
  const scratch = realpathSync(mkdtempSync(join(tmpdir(), 'runtime-build-alias-')));
  // Both the link and its target belong to this test. Recursive removal of
  // scratch unlinks directory symlinks rather than following their targets.
  t.after(() => rmSync(scratch, {recursive: true, force: true}));
  const physicalParent = join(scratch, 'physical'), logicalParent = join(scratch, 'logical');
  mkdirSync(physicalParent);
  symlinkSync(physicalParent, logicalParent, 'dir');
  assert.notEqual(logicalParent, realpathSync(logicalParent));
  const {result, calls, directory} = run(t, ['transfer-core'], {temporaryParent: logicalParent});
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(calls, expectedCalls(['transfer-core'], directory));
  assert.equal(dirname(directory), physicalParent);
  const output = packages['transfer-core'].destination;
  const physicalOutput = join(physicalParent, basename(directory), output);
  const logicalOutput = join(logicalParent, basename(directory), output);
  assert.equal(realpathSync(logicalOutput), physicalOutput);
  assert.deepEqual(readFileSync(physicalOutput), readFileSync(logicalOutput));
  const consumer = spawnSync(process.execPath, ['--input-type=module', '-e',
    `import {payload} from ${JSON.stringify(pathToFileURL(physicalOutput).href)};
     if (payload() !== 'fixture-remote_transfer_abi') throw new Error('Wrong original payload');`],
  {encoding: 'utf8', timeout: 30000});
  assert.equal(consumer.status, 0, consumer.stderr);
});

for (const names of [[], ...Object.keys(packages).map(name => [name]),
  ['local-node', 'run-host-core'], ['run-host-core', 'coordinator-core'],
  ['local-node', 'local-node']]) {
  test(`runtime preparation generates and checks each selected builder exactly once: ${names.join(',') || 'all'}`, t => {
    const {result, calls, directory} = run(t, names);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(calls, expectedCalls([...new Set(names.length ? names : Object.keys(packages))], directory));
  });
}

for (const name of Object.keys(packages)) {
  test(`${name} internal check rejects stale output and stops subsequent work`, t => {
    const {result, calls, directory} = run(t, [], {fail: name});
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, new RegExp(packages[name].stale));
    const expected = expectedCalls(Object.keys(packages), directory);
    const stop = expected.findIndex(call => call.args?.[0] === `scripts/${packages[name].builder}.mjs` &&
      call.args!.includes('--check'));
    assert.deepEqual(calls, expected.slice(0, stop + 1));
  });
}

for (const wrapper of ['result-access.mjs', 'result-delivery.mjs', 'result-delivery-store.mjs', 'publication-action.mjs', 'managed-failure.mjs']) {
  test(`runtime-only build refuses the old tracked ${wrapper} without repairing it`, t => {
    const {result, calls, directory} = run(t, [], {wrapper});
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /StaleRunHostResultAccessService/);
    assert.deepEqual(calls, expectedCalls(Object.keys(packages), directory).slice(0, 5));
    assert.equal(readFileSync(join(directory, `packages/run-host-core/${wrapper}`), 'utf8'), 'stale wrapper\n');
  });
}

test('run-host-core refuses a stale Checkpoint payload before subsequent work', t => {
  const {result, calls, directory} = run(t, ['run-host-core', 'coordinator-core'], {
    fail: 'run-host-core',
    stalePayload: 'packages/run-host-core/dist/checkpoint_runtime_node.js',
  });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /StaleRunHostCheckpointPackage/);
  assert.deepEqual(calls, expectedCalls(['run-host-core', 'coordinator-core'], directory).slice(0, 5));
});

for (const file of ['workers_finite.js', 'workers_finite_payload.js']) {
  test(`run-host-core refuses stale finite Worker ${file} before subsequent work`, t => {
    const {result, calls, directory} = run(t, ['run-host-core', 'coordinator-core'], {
      fail: 'run-host-core', stalePayload: `packages/run-host-core/dist/${file}`,
    });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /StaleRunHostWorkersFinitePackage/);
    assert.deepEqual(calls, expectedCalls(['run-host-core', 'coordinator-core'], directory).slice(0, 5));
  });
}

for (const name of Object.keys(packages)) {
  test(`${name} still rejects a generated nonbaseline contract version`, t => {
    const {result, calls} = run(t, [name], {version: name});
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Generated owned contracts require admitted production source/);
    assert.equal(calls.some(call => call.done), false);
  });
}

function assertRuntimePrepack(t: TestContext, name: string, stages: string[][]) {
  const directory = mkdtempSync(join(tmpdir(), 'runtime-prepack-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  put(directory, 'package.json', readFileSync(join(root, 'packages', name, 'package.json')));

  const bin = join(directory, 'bin');
  const trace = join(directory, 'calls.jsonl');
  const recorder = join(directory, 'record.cjs');
  const shell = join(directory, 'script-shell');
  mkdirSync(bin);
  writeFileSync(recorder, `const {appendFileSync} = require('node:fs');
const args = process.argv.slice(2);
appendFileSync(process.env.ACTQL_PREPACK_TRACE, JSON.stringify(args) + '\\n');
if (args[0] === process.env.ACTQL_PREPACK_FAIL) process.exitCode = 7;
`);
  writeFileSync(join(bin, 'node'), '#!/bin/sh\nexec "$ACTQL_PREPACK_NODE" "$ACTQL_PREPACK_RECORDER" "$@"\n', {mode: 0o700});
  writeFileSync(shell, '#!/bin/sh\nexport PATH="$ACTQL_PREPACK_BIN:$PATH"\nexec /bin/sh "$@"\n', {mode: 0o700});

  const invoke = (failure?: string) => {
    writeFileSync(trace, '');
    const result = spawnSync('npm', ['--silent', '--script-shell', shell, 'run', 'prepack'], {
      cwd: directory, encoding: 'utf8', env: {...process.env,
        npm_config_cache: join(directory, 'npm-cache'), ACTQL_PREPACK_BIN: bin,
        ACTQL_PREPACK_NODE: process.execPath, ACTQL_PREPACK_RECORDER: recorder,
        ACTQL_PREPACK_TRACE: trace, ACTQL_PREPACK_FAIL: failure,
      },
    });
    assert.ifError(result.error);
    assert.equal(result.signal, null, result.stderr);
    const calls = readFileSync(trace, 'utf8').split('\n').filter(Boolean).map(line => JSON.parse(line));
    return {status: result.status, calls};
  };
  assert.deepEqual(invoke(), {status: 0, calls: stages});
  for (const [index, [stage]] of stages.entries()) {
    assert.deepEqual(invoke(stage), {status: 7, calls: stages.slice(0, index + 1)});
  }
}

for (const name of Object.keys(packages)) {
  test(`${name} retains its real prepack runtime preparation`, t => {
    const runtime = ['../../scripts/build-runtime-packages.mjs', name];
    if (name !== 'local-node') {
      assertRuntimePrepack(t, name, [runtime]);
      return;
    }
    assertRuntimePrepack(t, name, [
      ['../../scripts/generate-credential-scope-binding.mjs', '--check'],
      runtime,
      ['../../scripts/build-local-node-adapters.mjs'],
    ]);
  });
}

test('a new Host manifest drives both the actual build command and copied runtime', t => {
  const {result, calls, directory} = run(t, ['local-node'], {additionalProvider: true});
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(calls[2].args, ['build', '--target', 'js', '--release',
    ...packages['local-node'].sources.slice(0, -1).map(source => `src/${source}`),
    'src/connectors/third/host_node', 'src/initial_control_bootstrap']);
  assert.match(readFileSync(join(directory,
    'packages/local-node/_build/js/release/build/connectors/third/host_node/host_node.js'),
  'utf8'), /independent-provider-fixture/);
});
