import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {admitFixtureUndici} from './fixtures/ordinary-undici-custody.fixture.mjs';
import {prepareSourceNodeClient} from './fixtures/source-node-client.mjs';

const localPackage = new URL('../../packages/local-node/', import.meta.url);
await prepareSourceNodeClient({duckdb: false});
const [{default: packageCustody}, {readVerifiedRegisteredSdkProvider}, validators] = await Promise.all([
  import(new URL('adapters/host-node/initial-control-package-custody.cjs', localPackage).href),
  import(new URL('adapters/host-node/verified-model-sdk.mjs', localPackage).href),
  import(new URL('../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js', import.meta.url).href),
]);
const providerId = 'models/candidate-fixture';

test('the original Host verifies SDK software and closes the options before supplying its factory', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-sdk-verified-custody-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const write = async (root, path, source) => {
    await mkdir(join(root, path, '..'), {recursive: true});
    await writeFile(join(root, path), source);
    return {path, bytes: Buffer.byteLength(source),
      sha256: createHash('sha256').update(source).digest('hex')};
  };
  const local = join(directory, 'local'), nodeModules = join(directory, 'node_modules');
  const adapterRoot = join(nodeModules, '@actql/provider-ai-sdk'), sdkRoot = join(nodeModules, 'fixture-sdk');
  const manifest = (root, name, entry, dependencies = {}) =>
    write(root, 'package.json', JSON.stringify({name, version: '1.0.0', type: 'module', exports: entry, dependencies}));
  const host = 'shared-local-host.mjs';
  const adapter = await write(adapterRoot, 'index.mjs', `
    export const optionNamespace = 'controlled';
    export const sdkProvider = 'fixture-provider';
    export const optionSchema = Object.freeze({mode: Object.freeze(['strict']), enabled: Object.freeze([true])});
    export const credentialBinding = Object.freeze({reference: 'fixture', header: 'x-fixture',
      endpoint: 'https://example.invalid/model', prefix: '', placeholder: 'fixture'});
    export const createLanguageModel = (factory, modelId, fetch) => factory(modelId, fetch);
    export const verifyRequest = (wire, call, route, options) => wire === call.expected &&
      route.modelId === 'model-a' && options.controlled.mode === 'strict';`);
  const sdk = await write(sdkRoot, 'index.mjs', `export let calls = 0;
    export function build(modelId, fetch) { calls++; return {modelId, fetch}; }`);
  const foreign = await write(sdkRoot, 'foreign.mjs', `export let calls = 0;
    export function build() { calls++; throw new Error('ForeignSdkFactoryMustNotRun'); }`);
  const lock = await write(adapterRoot, 'npm-shrinkwrap.json', '{"fixture":"original dependency lock"}');
  const images = [await manifest(local, '@actql/local-node', './index.mjs'),
    await write(local, 'index.mjs', ''), await write(local, host, 'export function connectSharedLocal() {}')];
  const undici = admitFixtureUndici({directory, root: local});
  const inventory = {
    images, packages: [], dependencies: [], optionalSdk: 0, optionalSdkCoverage: 'prepared',
    publicNode: null, publicNodeCoverage: 'absent',
    hostModule: host, hostValidator: 'connectSharedLocal', localPublicModule: 'index.mjs',
  };
  inventory.packages.push(
    {name: '@actql/provider-ai-sdk', version: '1.0.0', dependencies: [{name: 'fixture-sdk', package: 1}],
      images: [await manifest(adapterRoot, '@actql/provider-ai-sdk', './index.mjs',
        {'fixture-sdk': '1.0.0', undici: undici.version}), adapter, lock]},
    {name: 'fixture-sdk', version: '1.0.0', dependencies: [],
      images: [await manifest(sdkRoot, 'fixture-sdk', './index.mjs'), sdk, foreign]},
  );
  const undiciIndex = undici.include(inventory);
  inventory.packages[0].dependencies.push({name: 'undici', package: undiciIndex});
  const file = (image, packageName = '@actql/provider-ai-sdk') => Object.freeze({
    path: image.path, cid: 'sha256:' + image.sha256, packageName, version: '1.0.0'});
  const installed = Object.freeze({adapter: file(adapter), lock: file(lock), sdk: file(sdk, 'fixture-sdk')});
  const foreignInstalled = Object.freeze({...installed, sdk: file(foreign, 'fixture-sdk')});
  const sdkImageCustody = packageCustody.captureOrdinaryInitialControlPackageCustody(
    inventory, local, join(directory, 'entry.mjs'), [installed, foreignInstalled]);
  const read = original => packageCustody.readVerifiedSdkImages(sdkImageCustody, original);
  const {sdk: actualSdk} = read(installed);
  const {sdk: foreignSdk} = read(foreignInstalled);
  assert.notEqual(actualSdk.build, foreignSdk.build);
  sdkImageCustody.initializeHostNamespace();

  for (const mode of ['match', 'changed-artifact', 'different-module',
    'foreign-custody', 'foreign-lock', 'different-adapter-version', 'unbound-sdk', 'unsupported-option',
    'foreign-binding', 'foreign-endpoint', 'option-type']) {
    await t.test(mode, () => {
      const route = Object.freeze({selector: 'selected', modelId: 'model-a',
        apiMode: 'fixture', endpoint: mode === 'foreign-endpoint' ? 'https://example.invalid/other' : 'https://example.invalid/model'});
      const adapterVersion = mode === 'different-adapter-version' ? '2.0.0' : installed.adapter.version;
      const capability = Object.freeze({operation: 'structured_generate', adapter: 'supported', model: 'supported'});
      const first = Object.freeze({...route, structuredCapability: capability,
        credential: Object.freeze({reference: mode === 'foreign-binding' ? 'other' : 'fixture', header: 'x-fixture'}),
        providerOptions: Object.freeze({mode: mode === 'unsupported-option' ? 'unreviewed' : 'strict',
          enabled: mode === 'option-type' ? 'true' : true})});
      const second = Object.freeze({...first, selector: 'second', modelId: 'model-b', apiMode: 'alternate',
        structuredCapability: Object.freeze({...capability, model: 'unsupported'})});
      const sdkOriginal = Object.freeze({providerId, defaultSelector: first.selector, routes: Object.freeze([first, second]),
        lock: Object.freeze({...installed.lock, version: adapterVersion,
          packageName: mode === 'foreign-lock' ? 'fixture-sdk' : installed.lock.packageName}),
        adapter: Object.freeze({...installed.adapter, version: adapterVersion,
          cid: mode === 'changed-artifact' ? file(foreign).cid : installed.adapter.cid}),
        sdk: Object.freeze({...installed.sdk, path: mode === 'different-module' ? foreign.path : sdk.path,
          packageName: mode === 'unbound-sdk' ? '@actql/provider-ai-sdk' : installed.sdk.packageName, exportName: 'build'})});
      const callsBefore = actualSdk.calls;
      let selected, current = true;
      const verifiedSdkInstallations = new Map([[providerId, sdkOriginal]]);
      const checkOriginal = () => {
        if (!current) throw new Error('OriginalSdkHostClosed');
        if (verifiedSdkInstallations.get(providerId) !== sdkOriginal) {
          throw Object.assign(new Error('InvalidInstalledModelSdkInstallation'),
            {code: 'InvalidInstalledModelSdkInstallation'});
        }
      };
      const install = () => readVerifiedRegisteredSdkProvider(
        mode === 'foreign-custody' ? {...sdkImageCustody} : sdkImageCustody,
        sdkOriginal, providerId, validators, checkOriginal, checkOriginal);
      if (mode === 'match') {
        selected = install();
        assert.equal(actualSdk.calls, callsBefore, 'the Host does not initialize the SDK before preflight');
        assert.equal(selected.defaultSelector, 'selected');
        assert.deepEqual(selected.routes.map(item => [item.route.selector, item.route.modelId, item.route.apiMode,
          item.structuredCapability.model]), [['selected', 'model-a', 'fixture', 'supported'],
          ['second', 'model-b', 'alternate', 'unsupported']]);
        const [admitted] = selected.routes;
        assert.equal(admitted.sdkArtifactCid, file(sdk).cid);
        assert.equal(admitted.adapterArtifactCid, file(adapter).cid);
        assert.equal(admitted.lockArtifactCid, file(lock).cid);
        assert.equal(admitted.structuredCapability, capability);
        assert.deepEqual(admitted.providerOptions, {controlled: {mode: 'strict', enabled: true}});
        assert.deepEqual(admitted.credential.profile, {reference: 'fixture', header: 'x-fixture',
          endpoint: route.endpoint, prefix: ''});
        assert.ok(Object.isFrozen(admitted.providerOptions.controlled));
        const fetch = () => assert.fail('no network');
        assert.deepEqual(admitted.createLanguageModel(fetch), {modelId: 'model-a', fetch});
        assert.equal(admitted.verifyRequest('original', {expected: 'original'}), true);
        assert.equal(admitted.verifyRequest('changed', {expected: 'original'}), false);
        verifiedSdkInstallations.set(providerId, Object.freeze({...sdkOriginal}));
        assert.throws(() => admitted.createLanguageModel(fetch), {code: 'InvalidInstalledModelSdkInstallation'});
        assert.throws(() => admitted.verifyRequest('original', {expected: 'original'}),
          {code: 'InvalidInstalledModelSdkInstallation'});
        verifiedSdkInstallations.set(providerId, sdkOriginal);
        current = false;
        assert.throws(() => admitted.createLanguageModel(fetch), {message: 'OriginalSdkHostClosed'});
        assert.equal(actualSdk.calls, callsBefore + 1);
      } else {
        assert.throws(() => {selected = install();}, {code: {
          'changed-artifact': 'InitialControlPackageImageChanged',
          'different-module': 'InitialControlPackageImageChanged',
          'foreign-custody': 'InitialControlSdkImageUnavailable',
          'foreign-lock': 'InitialControlSdkImageUnavailable',
          'different-adapter-version': 'InitialControlPackageImageChanged',
          'unbound-sdk': 'InitialControlSdkImageUnavailable',
          'unsupported-option': 'UnsupportedInstalledModelSdkOption',
          'option-type': 'UnsupportedInstalledModelSdkOption',
          'foreign-binding': 'RegisteredSdkCredentialMismatch',
          'foreign-endpoint': 'RegisteredSdkCredentialMismatch',
        }[mode]});
        assert.equal(selected, undefined);
        assert.equal(actualSdk.calls, callsBefore);
        assert.equal(foreignSdk.calls, 0);
      }
    });
  }
});
