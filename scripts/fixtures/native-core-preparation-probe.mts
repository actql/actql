// Run the original CLI with declared compiler and fixture ports. The selection,
// parent namespace, and environment forwarded by the CLI remain real.
import {registerHooks} from 'node:module';
import {fileURLToPath} from 'node:url';

const {profiles, platform, args} = JSON.parse(process.argv[2]);
const cases = profiles.ordinary.cases + profiles.scoped.cases;
const entry = new URL('../test-native-core.mjs', import.meta.url);
const selection = new URL('../native-core-test-selection.mjs', import.meta.url);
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
ports.set('./native-schema-reply-loss-fixture.mjs', `
export * from ${JSON.stringify(new URL('../native-schema-reply-loss-fixture.mjs', import.meta.url).href)};
export function nativeSchemaReplyLossFixture() { console.log('NATIVE_PREPARATION schema-reply'); return {}; }
`);
ports.set('./native-core-pinned-sqlite.mjs', `
export function ordinaryNativeSqlitePreparation(root, scratch, args) {
  console.log('NATIVE_SQLITE_PLAN ' + JSON.stringify(args));
}
`);
ports.set('./native-core-scoped-profile.mjs', `
export function prepareNativeCoreScopedProfile(root, targetDirectory, args, {env}) {
  return {targetDirectory, environment: env};
}`);
ports.set('./native-runtime-bundle-fixture.mjs', `
export function prepareNativeRuntimeBundleLibraries() { return {}; }
`);
ports.set('./native-core-scoped-fixture.mjs', ports.get('./native-core-scoped-fixture.mjs') + `
export function nativeCoreScopedFixture() { return {}; }
export function nativeRelationFileCaptureFixture() { throw new Error('Unexpected relation capture'); }
export function nativeCoreModelFrameFixture() { throw new Error('Unexpected Model frame'); }
export function nativeRelationTargetIOFixture() { throw new Error('Unexpected relation target I/O'); }
export function nativeRelationTargetIOLineageFixture() { throw new Error('Unexpected relation lineage'); }
export function nativeClientFileResponseFixture() { throw new Error('Unexpected client file response'); }
`);
ports.set('node:child_process', `
import {EventEmitter} from 'node:events';
export function spawn() {
  const child = new EventEmitter();
  console.log('NATIVE_PREPARATION_COMPLETE');
  queueMicrotask(() => child.emit('close', 0, null));
  return child;
}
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
    const source = ports.get(specifier);
    if (source !== undefined) return {url: 'data:text/javascript,' + encodeURIComponent(source), shortCircuit: true};
  }
  return next(specifier, context);
}});
try {
  await import(entry.href);
} finally {
  hooks.deregister();
}
