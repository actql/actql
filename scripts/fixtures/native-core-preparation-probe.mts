// Run the original CLI with declared compiler and fixture ports. The selection,
// parent namespace, and environment forwarded by the CLI remain real.
import {registerHooks} from 'node:module';
import {fileURLToPath} from 'node:url';

const {profiles, platform, args} = JSON.parse(process.argv[2]);
const cases = profiles.ordinary.cases + profiles.scoped.cases;
const entry = new URL('../test-native-core.mjs', import.meta.url);
const selection = new URL('../native-core-test-selection.mjs', import.meta.url);
const scopedCompiler = new Error('Reached the scoped compiler boundary');
const prefix = 'NATIVE_PREPARATION ';

Object.defineProperty(process, 'platform', {value: platform});
process.argv = [process.execPath, fileURLToPath(entry), ...args];

const fixturePorts: Record<string, Record<string, string>> = {
  './native-project-configuration-fixture.mjs': {
    nativeProjectConfigurationFixture: 'project', nativeProjectContentCaseFixture: 'project-content',
  },
  './native-private-host-fixture.mjs': {
    nativePrivateHostFixture: 'private', nativeOriginalSigningFixture: 'signing',
  },
  './native-process-region-fixture.mjs': {nativeProcessRegionFixture: 'process'},
  './native-client-checkpoint-fixture.mjs': {nativeClientCheckpointFixture: 'checkpoint'},
  './native-runtime-reader-custody-fixture.mjs': {nativeRuntimeReaderCustodyFixture: 'reader'},
  './native-client-file-fixture.mjs': {nativeClientFileFixture: 'files'},
  './native-http-lifetime-fixture.mjs': {nativeHttpLifetimeFixture: 'http'},
  './native-core-scoped-fixture.mjs': {nativeCoreOrdinaryProcessFixture: 'ordinary'},
};

const ports = new Map(Object.entries(fixturePorts).map(([path, names]) => [path,
  Object.entries(names).map(([name, tag]) =>
    `export function ${name}() { console.log(${JSON.stringify(prefix + tag)}); return {}; }`).join('\n'),
]));
ports.set('./native-core-test-selection.mjs', `export * from ${JSON.stringify(selection.href)};
export function selectNativeCoreTestProfiles() {
  return {selection: {profiles: ${JSON.stringify(profiles)}, cases: ${cases}, executionScope: {originalCases: ${cases}}}};
}`);
ports.set('./native-core-platform-packages.mjs',
  'export function readNativeCorePlatformPackages() { return {common: [], importers: [], darwin: []}; }');
ports.set('./native-core-c-compiler.mjs', 'export function nativeCoreCCompiler() { return {}; }');
ports.set('node:child_process', `
export function spawn() { throw new Error('Unexpected child before scoped compilation'); }
export function spawnSync(program, args, {env} = {}) {
  if (program === 'cc' && args.some(arg => arg.endsWith('/native-unclosed-sqlite.c'))) {
    console.log(${JSON.stringify(prefix + 'wal')});
  } else {
    if (env?.ACTQL_TEST_NATIVE_BOUNDED_FILES_ROOT !== undefined) console.log(${JSON.stringify(prefix + 'bounded')});
    console.log('NATIVE_PREPARATION_COMPLETE');
  }
  return {status: 0, signal: null};
}
`);

const hooks = registerHooks({resolve(specifier, context, next) {
  if (context.parentURL === entry.href) {
    if (specifier === './native-core-scoped-profile.mjs') throw scopedCompiler;
    const source = ports.get(specifier);
    if (source !== undefined) return {url: 'data:text/javascript,' + encodeURIComponent(source), shortCircuit: true};
  }
  return next(specifier, context);
}});
try {
  await import(entry.href);
} catch (error) {
  if (error !== scopedCompiler) throw error;
  console.log('NATIVE_PREPARATION_COMPLETE');
} finally {
  hooks.deregister();
}
