import {hostBundleInput} from './fixtures/connector-bundle-inputs.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitDeclaredList, checkDeclaredReadRequests} from './connector-declared-list.mjs';
import {readConnectorBundle} from './connector-manifest-selection.mjs';
import {installStrategyContributions} from '../adapters/connectors-builtin/strategy.generated.mjs';
import '../adapters/host-node/installation.test.mjs';
import type {localStrategyContribution} from '../adapters/local-node/strategy-bundle.mjs';

// Fixture runtimes omit unused factories and can return invalid module selections.
type FixtureInstaller = (moon: object, setup: unknown, checked: (value: unknown) => unknown,
  options?: unknown) => ReturnType<typeof installStrategyContributions>;
type LocalContribution = ReturnType<typeof localStrategyContribution> & {finish?: never};

test('declared lists reserve cursor parameters and accept only typed projection slots', () => {
  const read = (path: string) => admitDeclaredList(JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf8')));
  const slack = read('../src/connectors/slack/conversations-list.json');
  assert(slack.pagination.kind === 'cursor');
  assert.equal(slack.pagination.flag, undefined);
  const cursorParameter = slack.pagination.parameter;
  assert.throws(() => admitDeclaredList({
    ...slack, read: {...slack.read, fixed: [[cursorParameter, 'replacement']]},
  }), /InvalidDeclaredListSourceDefinition/u);
  assert.throws(() => admitDeclaredList({
    ...slack, fields: [...slack.fields, {name: 'unsupported', type: 'string', nullable: true, derived: 'someFunction()'}],
  }), /InvalidDeclaredListSourceDefinition/u);
});

test('declared read requests bind query parameters through checked typed slots', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-declared-reads-'));
  const input = join(directory, 'read-requests.json');
  const output = join(directory, 'read_requests.generated.mbt');
  const definition = {method: 'GET', path: '/records/{id}', query: [['archived', 'false']],
    queryInPath: false, parameters: [{name: 'limit', optional: false}, {name: 'after', optional: true}]};
  try {
    writeFileSync(input, JSON.stringify({records: definition}));
    checkDeclaredReadRequests(input, output, true);
    checkDeclaredReadRequests(input, output, false);
    const generated = readFileSync(output, 'utf8');
    assert.match(generated, /parameter_0 : String,/u);
    assert.match(generated, /parameter_1 : String\?,/u);
    for (const invalid of [
      {...definition, parameters: [{name: 'archived', optional: false}]},
      {...definition, parameters: [{name: 'limit', optional: 'runtimeExpression()'}]},
      {...definition, queryInPath: true},
      {...definition, path: '/records/{id}/../escape'},
    ]) {
      writeFileSync(input, JSON.stringify({records: invalid}));
      assert.throws(() => checkDeclaredReadRequests(input, output, true), /InvalidDeclaredReadRequests/u);
      assert.equal(readFileSync(output, 'utf8'), generated);
    }
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
});

test('a connector can select its own package for portable read requests', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-portable-read-manifest-'));
  const path = join(directory, 'connector-bundle.json');
  const asset = `src/connectors/${basename(directory)}/read-requests.json`;
  const manifest = {installation: {assets: [asset]}, portableReadRequestsPackage: 'request_catalog'};
  try {
    writeFileSync(path, JSON.stringify(manifest));
    assert.equal(readConnectorBundle(path).portableReadRequestsPackage, 'request_catalog');
    for (const invalid of [
      {...manifest, portableReadRequestsPackage: '../foreign'},
      {...manifest, installation: {assets: []}},
    ]) {
      writeFileSync(path, JSON.stringify(invalid));
      assert.throws(() => readConnectorBundle(path), /Invalid portable read request package/u);
    }
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
});

test('Node installation touches only the configured module subset', async () => {
  const setup = {};
  const registration = {};
  const task = {};
  let executions = 0;
  let taskReads = 0;
  let inputReads = 0;
  const moon = new Proxy({
    strategyHostTask: (value: unknown) => {
      assert.equal(value, task); taskReads++; return 0;
    },
    strategyHostBeginManagedFailureProgress: () => ({}),
    strategyHostRecordManagedFailureAdditionalClosed: () => true,
    strategyHostRecordManagedFailureOperationsCloseAttempted: () => true,
    strategyHostRecordManagedFailureOperationsClosed: () => true,
    strategyHostRecordManagedFailureCleanupStopped: () => true,
    strategyHostRecordManagedFailureExecutionSettled: () => true,
    strategyHostRecordManagedFailureCleanupRefreshed: () => true,
    strategyHostManagedFailureAction: () => 5,
    strategyHostModules: (value: unknown) => { assert.equal(value, setup); return ['local']; },
    strategyModule_local_Registration: (value: unknown) => { assert.equal(value, setup); return registration; },
    strategyModule_local_ManagedStartSample: undefined,
    strategyModule_local_ReturnPendingSample: undefined,
    strategyHostRegistrationSelectionKey: (value: unknown) => {
      assert.equal(value, registration);
      return 'local-test';
    },
    strategyModule_local_Dispatch: (owner: unknown, value: unknown) => {
      assert.equal(owner, setup); assert.equal(value, task); executions++;
      return {
        input_at(index: number) {
          assert.equal(index, 0);
          inputReads++;
          return undefined;
        },
        advance: () => ({complete: true, progress: 0n, work: 0n}),
        settle() {}, complete() {},
        guard_usage: () => [0, 0, 0], close() {}};
    },
  }, {
    get(target, key) {
      assert.ok(Object.hasOwn(target, key), `Absent module accessed ${String(key)}`);
      return target[key as keyof typeof target];
    },
  });
  const options = new Proxy({}, {get() { throw new Error('Absent module read settings'); }});
  const entries = await (installStrategyContributions as FixtureInstaller)(moon, setup, value => value, {duckdb: options}) as readonly LocalContribution[];
  assert.equal(entries.length, 1);
  assert.equal(entries[0].registration, registration);
  assert.equal(entries[0].relationSample, false);
  await entries[0].run(task);
  assert.equal(executions, 1);
  assert.equal(taskReads, 1);
  assert.equal(inputReads, 1);
  assert.equal(entries[0].finish, undefined);
  assert.ok(Object.isFrozen(entries));
});

test('empty installation invokes no factory and malformed subsets fail before any factory', async () => {
  for (const keys of [[], ['local', 'local'], ['local', 'not-installed'], undefined]) {
    let configured = 0;
    const moon = {
      strategyHostModules: () => keys,
      strategyModule_local_Registration: () => { configured++; return {}; },
    };
    if (Array.isArray(keys) && keys.length === 0) {
      assert.deepEqual(await (installStrategyContributions as FixtureInstaller)(moon, {}, x => x), []);
    } else {
      await assert.rejects((installStrategyContributions as FixtureInstaller)(moon, {}, x => x), /unique Node implementation/);
    }
    assert.equal(configured, 0);
  }
});

test('connector host manifests select the Salesforce profile publisher and refuse malformed declarations', async t => {
  const {mkdtempSync, mkdirSync, writeFileSync, rmSync} = await import('node:fs');
  const {join} = await import('node:path');
  const {tmpdir} = await import('node:os');
  const root = fileURLToPath(new URL('../', import.meta.url));
  if (!existsSync(join(root, 'src/connectors/salesforce/connector-bundle.json'))) {
    t.skip('the JS-only Host subset intentionally omits connector manifests');
    return;
  }
  const {checkHostBundle, generateInstallations, readHostBundles} = await import('./connector-node-bundles.mjs');
  const salesforce = readConnectorBundle(join(root, 'src/connectors/salesforce/connector-bundle.json'));
  assert.equal(salesforce.moonHttpSource?.profilePublication, 'publish_installed_salesforce_profile');
  const declared = readHostBundles(root);
  assert.ok(declared.some(entry => entry.name === 'salesforce'));

  type InstallationFixture = {
    registration: string; revision: string; providerBundle: string; responseHeaders: string[];
    source: {
      profileVersion: string; module: string;
      exports: {check: string; identityParts: string; load?: string; extra?: string};
    };
    effect?: InstallationFixture['source'] & {identityProfile?: unknown};
    extra?: number;
    unknown?: object;
  };
  const scratch = mkdtempSync(join(tmpdir(), 'actql-host-bundle-'));
  try {
    const ambiguous = join(scratch, 'example', 'connector-bundle.json');
    mkdirSync(join(scratch, 'example'), {recursive: true});
    writeFileSync(ambiguous, JSON.stringify({acquisition: {moonbit: {
      package: 'host', kind: 'read', factory: 'admit',
      publication: 'prepare_metadata', profilePublication: 'prepare_profile',
    }}}));
    assert.throws(() => readConnectorBundle(ambiguous), /Invalid shared HTTP Source registration/);

    const write = (manifest: {installation: InstallationFixture}, name = 'example') => {
      const directory = join(scratch, 'src/connectors', name);
      mkdirSync(directory, {recursive: true});
      const path = join(directory, 'connector-bundle.json');
      writeFileSync(path, JSON.stringify(hostBundleInput(manifest.installation)));
      return path;
    };
    mkdirSync(join(scratch, 'src/connectors/example/host_node'), {recursive: true});
    writeFileSync(join(scratch, 'src/connectors/example/host_node/moon.pkg'),
      'supported_targets = "js"\n\npkgtype(kind: "foreign_library")\n');
    mkdirSync(join(scratch, 'adapters/connectors/example/host'), {recursive: true});
    writeFileSync(join(scratch, 'adapters/connectors/example/host/installed-example-source.mjs'),
      'export function checkExample() {}\nexport async function partsExample() {}\n' +
      'export async function loadExample() {}\n');
    const valid = (): {installation: InstallationFixture} => ({installation: {
      registration: 'example', revision: 'example/0.1',
      providerBundle: 'connectors/example/host_node', responseHeaders: ['link'],
      source: {profileVersion: 'actql-installed-example-source/0.1',
        module: 'adapters/connectors/example/host/installed-example-source.mjs',
        exports: {check: 'checkExample', identityParts: 'partsExample', load: 'loadExample'}}}});
    const checked = checkHostBundle(scratch, 'example', write(valid()));
    assert.equal(checked.registration, 'example');
    assert.match(generateInstallations([checked],
      join(scratch, 'adapters/connectors-builtin/installations.generated.mjs'), scratch),
    /import\("\.\.\/connectors\/example\/host\/installed-example-source\.mjs"\)/);
    assert.throws(() => generateInstallations([checked, {...checked, name: 'twin'}],
      join(scratch, 'adapters/connectors-builtin/installations.generated.mjs'), scratch),
    /Duplicate installed source profile version/);
    const mutate = (change: (installation: InstallationFixture) => void, reason: string) => {
      const manifest = valid();
      change(manifest.installation);
      assert.throws(() => checkHostBundle(scratch, 'example', write(manifest)),
        new RegExp(`Invalid Host bundle manifest \\(${reason}\\)`), reason);
    };
    mutate(installation => { installation.extra = 1; }, 'keys');
    mutate(installation => { installation.registration = 'other'; }, 'registration');
    mutate(installation => { installation.revision = 'example-0.1'; }, 'revision');
    mutate(installation => { installation.providerBundle = 'connectors/other/host_node'; }, 'providerBundle');
    mutate(installation => { installation.providerBundle = 'connectors/example/missing'; }, 'providerBundle package');
    mutate(installation => { installation.responseHeaders = ['Link']; }, 'responseHeaders');
    mutate(installation => { installation.responseHeaders = ['link', 'link']; }, 'responseHeaders');
    mutate(installation => { installation.responseHeaders = ['set-cookie']; }, 'responseHeaders');
    mutate(installation => { installation.responseHeaders =
      Array.from({length: 17}, (_, index) => `x-${index}`); }, 'responseHeaders');
    mutate(installation => { installation.effect = {...installation.source}; }, 'effect profileVersion');
    mutate(installation => { installation.effect = {...installation.source,
      profileVersion: 'actql-installed-example-effect/0.1', module: 'adapters/host-node/x.mjs'}; }, 'effect module');
    mutate(installation => { installation.unknown = {}; }, 'keys');
    {
      const manifest = valid();
      manifest.installation.effect = {...manifest.installation.source,
        profileVersion: 'actql-installed-example-effect/0.1'};
      const withEffect = checkHostBundle(scratch, 'example', write(manifest));
      assert.equal(withEffect.effect!.profileVersion, 'actql-installed-example-effect/0.1');
      assert.match(generateInstallations([withEffect],
        join(scratch, 'adapters/connectors-builtin/installations.generated.mjs'), scratch),
      /effect: Object\.freeze\(\{\n      profileVersion: "actql-installed-example-effect\/0\.1"/);
      const originalIdentityProfile = {
        continuation: 'actql-example-effect-continuation/0.1',
        continuationBinding: 'publication_generation_cid',
        dispatch: 'actql-example-effect-dispatch/0.1',
        recovery: 'actql-example-effect-recovery/0.1',
        source: 'actql-example-effect-source/0.1',
        targetCheck: 'actql-example-effect-target-check/0.1',
        unit: 'actql-example-effect-unit/0.1',
      };
      manifest.installation.effect!.identityProfile = originalIdentityProfile;
      const registered = checkHostBundle(scratch, 'example', write(manifest));
      assert.deepEqual(registered.effect!.identityProfile, originalIdentityProfile);
      const invalidProfiles = [null, {},
        {...originalIdentityProfile, extra: 'value'},
        {...originalIdentityProfile, continuationBinding: 'unregistered'},
        {...originalIdentityProfile, unit: ['actql-example-unit', '0.2'].join('/')}];
      for (const identityProfile of invalidProfiles) {
        manifest.installation.effect!.identityProfile = identityProfile;
        assert.throws(() => checkHostBundle(scratch, 'example', write(manifest)),
          /Invalid Host bundle manifest \(effect identityProfile\)/);
      }
      assert.throws(() => generateInstallations([withEffect, {...withEffect,
        source: undefined, name: 'twin'}],
      join(scratch, 'adapters/connectors-builtin/installations.generated.mjs'), scratch),
      /Duplicate installed Effect profile version/);
    }
    mutate(installation => { installation.source.profileVersion = 'actql-installed-example-source'; }, 'profileVersion');
    mutate(installation => { installation.source.module = 'adapters/host-node/installed-source.mjs'; }, 'module');
    mutate(installation => { delete installation.source.exports.load; }, 'exports keys');
    mutate(installation => { installation.source.exports.extra = 'x'; }, 'exports keys');
    mutate(installation => { installation.source.exports.load = 'missingExport'; }, 'export load');
    writeFileSync(join(scratch, 'src/connectors/example/host_node/moon.pkg'),
      'supported_targets = "+js+wasm+native"\n');
    mutate(() => {}, 'providerBundle kind');
  } finally {
    rmSync(scratch, {recursive: true, force: true});
  }
});
