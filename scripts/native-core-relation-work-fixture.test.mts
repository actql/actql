import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync,
  statSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {nativeCoreScopedAllocationProfile, nativeScopedTestFiles}
  from './native-core-test-selection.mjs';
import {prepareNativeCoreRelationRuntime,
  runNativeRelationInputEmitter, selectNativeRelationBundle,
  verifyNativeRelationProducerInputs}
  from './native-core-relation-work-fixture.mjs';

function namespace(t: TestContext) {
  const path = mkdtempSync(join(tmpdir(), 'actql-core-relation-input-'));
  t.after(() => rmSync(path, {recursive: true, force: true}));
  return path;
}

// Metadata ports are not component bytes and cannot be admitted as a runtime.
function bundleMetadata(target: string) {
  const suffix = target === 'darwin-arm64' ? 'dylib' : 'so';
  const components = {sqliteLibrary: `/components/sqlite/libactql_sqlite_component.${suffix}`,
    cryptoLibrary: `/components/crypto/libactql_crypto_component.${suffix}`};
  const bundle = {source: 'a'.repeat(40), target, providers: 0, loaded: false, initialized: false,
    sqlite: {path: components.sqliteLibrary, bytes: 1, sha256: 'b'.repeat(64)},
    crypto: {path: components.cryptoLibrary, bytes: 1, sha256: 'c'.repeat(64)},
    producer_receipts: {sqlite: {path: '/components/sqlite/process-producer.json'},
      crypto: {path: '/components/crypto/producer.json'}}};
  return {components, bundle};
}

test('Native request Effect selects its exact scoped file without moving Local allocation profiles', () => {
  const requestEffect = 'src/platform_native/client_host/native_test/request_effect_test.mbt';
  assert.equal(nativeScopedTestFiles.filter(file => file === requestEffect).length, 1);
  assert.equal(nativeCoreScopedAllocationProfile(requestEffect), 'scoped-review-values');
  for (const file of ['src/platform_native/client_host/local_store_execution_wbtest.mbt',
    'src/cmd/native_client/local_command_business_wbtest.mbt'])
    assert.equal(nativeCoreScopedAllocationProfile(file), 'runtime-values');
  for (const file of ['src/platform_native/installed_arena_control/original_read_consumer_scoped_wbtest.mbt',
    'src/platform_native/installed_arena_control/retained_execution_physical_scoped_wbtest.mbt'])
    assert.equal(nativeCoreScopedAllocationProfile(file), 'scoped-review-values');
});

test('Native relation input metadata requires the current source and exact platform-owned component paths', () => {
  for (const target of ['darwin-arm64', 'linux-x64']) {
    const {bundle, components} = bundleMetadata(target);
    assert.deepEqual(selectNativeRelationBundle(bundle, components, bundle.source, target),
      {directory: '/components', platform: target === 'linux-x64' ? 'linux-x64-gnu' : target});
    for (const edit of [copy => {copy.source = 'd'.repeat(40);}, copy => {copy.target = 'other';},
      copy => {copy.providers = 1;}, copy => {copy.loaded = true;}, copy => {copy.initialized = true;},
      copy => {copy.sqlite.path = '/borrowed/sqlite.so';},
      copy => {copy.crypto.sha256 = 'unverified';}, copy => {copy.crypto.bytes = 0;},
      copy => {copy.sqlite.bytes = 64 * 1024 ** 2 + 1;},
      copy => {copy.producer_receipts.crypto.path = '/borrowed/producer.json';}] as ((copy: typeof bundle) => void)[]) {
      const changed = structuredClone(bundle); edit(changed);
      assert.throws(() => selectNativeRelationBundle(changed, components, bundle.source, target));
    }
    assert.throws(() => selectNativeRelationBundle(bundle, {...components, cryptoLibrary: '/foreign/crypto.dylib'}, bundle.source, target));
  }
});

test('Native relation input preparation refuses dirty or missing current provenance before Common emission', async t => {
  const root = namespace(t), components = {sqliteLibrary: join(root, 'sqlite/libactql_sqlite_component.so'),
    cryptoLibrary: join(root, 'crypto/libactql_crypto_component.so')};
  for (const dirty of [true, false]) {
    const calls = [], destination = join(root, dirty ? 'dirty' : 'missing');
    const execute = (command: string, args: readonly string[]) => {
      calls.push([command, args]); assert.equal(command, 'git');
      return args[0] === 'rev-parse' ? 'a'.repeat(40) + '\n' : dirty ? ' M source.mbt\n' : '';
    };
    await assert.rejects(prepareNativeCoreRelationRuntime(root, destination, components,
      {execute, platform: 'linux', arch: 'x64'}));
    assert.equal(existsSync(destination), false);
    assert.equal(calls.length, 2);
  }
});

test('Native relation producer provenance verifies source inputs and installed archive bytes', t => {
  const root = namespace(t);
  const source = join(root, 'openssl.tar.gz'), archive = join(root, 'libcrypto.a');
  const makeOriginal = (path: string, body: string) => {
    writeFileSync(path, body, {mode: 0o600});
    return {bytes: Buffer.byteLength(body), sha256: createHash('sha256').update(body).digest('hex')};
  };
  const inputs = {[source]: makeOriginal(source, 'original source archive')};
  const installedFiles = {[archive]: makeOriginal(archive, 'original built library')};
  const receipt: Parameters<typeof verifyNativeRelationProducerInputs>[0] = {
    source: 'a'.repeat(40), target: 'aarch64-apple-darwin', inputs: {...inputs, ...installedFiles},
    static_source: {source: 'a'.repeat(40), target: 'aarch64-apple-darwin', inputs, installed_files: installedFiles},
  };
  verifyNativeRelationProducerInputs(receipt);
  const omitted = structuredClone(receipt); delete omitted.inputs[archive];
  assert.throws(() => verifyNativeRelationProducerInputs(omitted));
  const foreign = structuredClone(receipt); foreign.static_source!.source = 'b'.repeat(40);
  assert.throws(() => verifyNativeRelationProducerInputs(foreign));
  const incomplete = structuredClone(receipt); delete incomplete.static_source!.installed_files[archive];
  assert.throws(() => verifyNativeRelationProducerInputs(incomplete));
  writeFileSync(archive, 'changed library');
  assert.throws(() => verifyNativeRelationProducerInputs(receipt));
});

test('Native relation Common emitter is bounded, nonzero, JS-only setup with explicit private destinations', () => {
  type Call = Parameters<Parameters<typeof runNativeRelationInputEmitter>[4]>;
  const calls: Call[] = [], execute = (...args: Call) => calls.push(args);
  const outputs = {ACTQL_TEST_NATIVE_RELATION_ENVIRONMENT_OUTPUT: '/new/environment.json',
    ACTQL_TEST_NATIVE_RELATION_BASELINE_ASSETS_OUTPUT: '/new/assets.json'};
  runNativeRelationInputEmitter('/checkout', '/new/js-target', outputs, {
    ACTQL_TEST_NATIVE_RELATION_ENVIRONMENT_OUTPUT: '/stale/environment.json',
    ACTQL_TEST_NATIVE_RELATION_CONFIGURATION_INPUTS: '/stale/configuration.json',
    ACTQL_TEST_NATIVE_RELATION_AUDIT_ROOT: '/foreign/audit-inputs',
    PATH: '/pinned',
  }, execute, 300);
  assert.equal(calls.length, 1);
  const [command, args, options] = calls[0];
  assert.equal(command, process.execPath);
  assert.match(args[2], /runFocusedTests\('moon'/u);
  assert.match(args[2], /"--target","js"/u);
  assert.match(args[2], /"--target-dir","\/new\/js-target"/u);
  assert.match(args[2], /"src\/native_relation_fixture_inputs"/u);
  assert.match(args[2], /timeout: 300000/u);
  assert.equal(options.timeout, 310000);
  assert.deepEqual(options.env, {...outputs, PATH: '/pinned'});
  for (const seconds of [0, Infinity, 901]) assert.throws(() =>
    runNativeRelationInputEmitter('/checkout', '/new/target', outputs, {}, execute, seconds));
  assert.throws(() => runNativeRelationInputEmitter('/checkout', '/new/target',
    {ACTQL_EXECUTE_QUERY: '/query'}, {}, execute, 300));
  assert.throws(() => runNativeRelationInputEmitter('/checkout', '/new/target',
    {ACTQL_TEST_NATIVE_RELATION_CONFIGURATION_INPUTS: 'relative'}, {}, execute, 300));
  assert.equal(calls.length, 1);
});
