import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, symlinkSync, unlinkSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {runInNewContext} from 'node:vm';
import test from 'node:test';
import {initialControlPackageOriginal, renderInitialControlPackageOriginal}
  from './initial-control-package-images.mjs';

import type {TestContext} from 'node:test';
import type {BinaryLike} from 'node:crypto';

type RenderOptions = Parameters<typeof renderInitialControlPackageOriginal>[0];
type Fact = {path: string; bytes: number; sha256: string};
type Dependency = {name: string; package: number; local?: boolean};
type Engine = {node: string; v8: string; openssl: string; platform: string; arch: string;
  libraries: Record<string, string>; eager: boolean};
// Unchecked generated DATA read by the original independent fixture assertions.
type Inventory = {images: Fact[]; nativeImages: Fact[];
  packages: {name: string; images: Fact[]}[]; dependencies: Dependency[];
  publicNode: {name: string; images: Fact[]; dependencies: Dependency[]};
  publicNodeCoverage: string; optionalSdkCoverage: string; optionalSdk: unknown;
  localPublicModule: string; hostModule: string; hostValidator: string;
  sourceBytes: number; engine: Engine; ordinaryEngine: Engine;
  engineProfiles: {engine: Engine; ordinaryEngine: Engine}[]};
type Fixture = ReturnType<typeof fixture>;

const sha = (value: BinaryLike) => createHash('sha256').update(value).digest('hex');
function fixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-initial-control-image-'));
  t.after(() => rmSync(root, {recursive: true}));
  const put = (path: string, bytes: string | Uint8Array) => {
    const selected = join(root, path);
    mkdirSync(dirname(selected), {recursive: true});
    writeFileSync(selected, bytes);
  };
  const destination = join(root, 'packages/local-node');
  put('packages/local-node/package.json', JSON.stringify({name: '@actql/local-node',
    version: '0.0.0-development', type: 'module', exports: {'.': './index.mjs',
      './selected-infer-startup': './selected-infer-startup.cjs'},
    dependencies: {'@actql/sdk': '0.0.0-development', '@actql/client-wire': '0.0.0-development'}}));
  put('packages/local-node/index.mjs', 'export const selected = "original-local-entry";\n');
  put('packages/local-node/selected-infer-startup.cjs', "module.exports = Object.freeze({});\n");
  for (const [name, source] of [['sdk', 'export const sdk = "original-sdk";\n'],
    ['client-wire', 'export const wire = "original-wire";\n']] as const) {
    put(`packages/${name}/package.json`, JSON.stringify({name: '@actql/' + name,
      version: '0.0.0-development', type: 'module', files: ['index.mjs'], exports: './index.mjs',
      ...(name === 'sdk' ? {dependencies: {'@actql/client-wire': '0.0.0-development'}} : {})}));
    put(`packages/${name}/index.mjs`, source);
  }
  mkdirSync(join(root, 'node_modules/@actql'), {recursive: true});
  symlinkSync(join(root, 'packages/client-wire'), join(root, 'node_modules/@actql/client-wire'));
  const runtimePath = 'common/common.js';
  put('packages/local-node/_build/js/release/build/' + runtimePath,
    'export const common = "independent-runtime-fixture";\n');
  const inputs: RenderOptions['inputs'] = {runtimeFiles: [runtimePath]};
  const absent = Buffer.from("'use strict';\nmodule.exports = Object.freeze({imageInventory:undefined});\n");
  const outputs = new Map([[initialControlPackageOriginal, absent],
    ['adapters/host-node/embedded-local.mjs', Buffer.from('export function originalHost() {}\n')],
    ['spec/selected.json', Buffer.from('{"original":"exact-data"}\n')]]);
  const options: Omit<RenderOptions, 'nativeOutputs' | 'outputs'> & {outputs: Map<string, Buffer>; nativeOutputs?: Map<string, Buffer>} = {root, destination, inputs, outputs};
  const render = () => renderInitialControlPackageOriginal(options);
  const read = (bytes: Buffer) => {
    const module: {exports?: {imageInventory: Inventory}} = {exports: undefined};
    runInNewContext(bytes.toString('utf8'), {module});
    return JSON.parse(JSON.stringify(module.exports!.imageInventory)) as Inventory;
  };
  return {root, destination, put, inputs, outputs, absent, options, render, read};
}

function addPublicNode(f: Fixture, dependencies: Record<string, string> = {'@actql/local-node': '0.0.0-development',
  '@actql/sdk': '0.0.0-development'}) {
  f.put('packages/node/package.json', JSON.stringify({name: '@actql/node',
    version: '0.0.0-development', type: 'module', exports: './index.mjs',
    files: ['index.mjs', 'selected-infer-startup.cjs'], dependencies}));
  f.put('packages/node/index.mjs', 'export const facade = "original-node-facade";\n');
  f.put('packages/node/selected-infer-startup.cjs', 'module.exports = {};\n');
  for (const name of ['sdk', 'local-node']) {
    symlinkSync(join(f.root, 'packages', name), join(f.root, 'node_modules/@actql', name));
  }
}

test('the public Node facade has distinct Source facts and the same Local dependency binding', t => {
  const f = fixture(t); addPublicNode(f);
  const value = f.read(f.render());
  assert.equal(value.localPublicModule, 'index.mjs');
  assert.equal(value.publicNodeCoverage, 'prepared');
  assert.equal(value.publicNode.name, '@actql/node');
  assert.equal(value.publicNode.images.find(item => item.path === 'index.mjs')!.sha256,
    sha('export const facade = "original-node-facade";\n'));
  assert.deepEqual(value.publicNode.dependencies.find(item => item.name === '@actql/local-node'),
    {name: '@actql/local-node', local: true});
  assert.equal(value.packages[value.publicNode.dependencies.find(item => item.name === '@actql/sdk')!.package].name,
    '@actql/sdk');
  assert.equal(value.images.some(item => item.sha256 === value.publicNode.images[0].sha256), false);
  assert.equal(f.render().includes(Buffer.from(f.root)), false);
});

test('the normal Local image captures the pinned Undici once for Local and selected SDK consumers', t => {
  const f = fixture(t);
  const manifest = JSON.parse(readFileSync(join(f.destination, 'package.json'), 'utf8'));
  manifest.dependencies.undici = '7.30.0';
  f.put('packages/local-node/package.json', JSON.stringify(manifest));
  const original = dirname(createRequire(import.meta.url).resolve('undici/package.json'));
  symlinkSync(original, join(f.root, 'node_modules/undici'));
  const verify = (value: Inventory) => {
    const selected = value.dependencies.find(binding => binding.name === 'undici')!;
    const group = value.packages[selected.package];
    assert.equal(group.name, 'undici');
    assert.equal(value.packages.filter(other => other.name === 'undici').length, 1);
    for (const path of ['index.js', 'lib/llhttp/llhttp-wasm.js', 'lib/llhttp/llhttp_simd-wasm.js']) {
      const bytes = readFileSync(join(original, path));
      assert.deepEqual(group.images.find(image => image.path === path), {path, bytes: bytes.length, sha256: sha(bytes)});
    }
    return selected;
  };
  const withoutSdk = f.read(f.render());
  const mandatory = verify(withoutSdk);
  assert.equal(withoutSdk.optionalSdkCoverage, 'absent');
  f.put('packages/provider-ai-sdk/package.json', JSON.stringify({name: '@actql/provider-ai-sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    dependencies: {undici: '7.30.0'}, peerDependencies: {'@actql/local-node': '0.0.0-development'}}));
  f.put('packages/provider-ai-sdk/index.mjs', 'export const prepared = true;\n');
  symlinkSync(f.destination, join(f.root, 'node_modules/@actql/local-node'));
  const prepared = f.read(f.render());
  assert.equal(prepared.optionalSdkCoverage, 'prepared');
  assert.deepEqual(verify(prepared), mandatory);
  const sdk = prepared.packages[prepared.optionalSdk as number] as Inventory['packages'][number] &
    {dependencies: Dependency[]};
  assert.deepEqual(sdk.dependencies, [{name: '@actql/local-node', local: true}, mandatory]);
  manifest.dependencies.undici = '7.30.1';
  f.put('packages/local-node/package.json', JSON.stringify(manifest));
  assert.throws(f.render, /WrongInitialControlDependencyVersion:undici/u);
});

test('an extracted Local image resolves dependencies only from the explicit producer package', t => {
  const f = fixture(t);
  const manifest = JSON.parse(readFileSync(join(f.destination, 'package.json'), 'utf8'));
  manifest.dependencies.undici = '7.30.0';
  f.put('packages/local-node/package.json', JSON.stringify(manifest));
  const undici = {name: 'undici', version: '7.30.0', main: 'index.js'};
  f.put('node_modules/undici/package.json', JSON.stringify(undici));
  f.put('node_modules/undici/index.js', 'module.exports = "producer dependency";\n');
  f.put('packages/provider-ai-sdk/package.json', JSON.stringify({name: '@actql/provider-ai-sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    peerDependencies: {'@actql/local-node': '0.0.0-development'}}));
  f.put('packages/provider-ai-sdk/index.mjs', 'export const prepared = true;\n');
  const peer = join(f.root, 'node_modules/@actql/local-node');
  symlinkSync(f.destination, peer);
  const expected = f.render();
  const extracted = mkdtempSync(join(tmpdir(), 'actql-extracted-local-image-'));
  t.after(() => rmSync(extracted, {recursive: true}));
  cpSync(f.destination, extracted, {recursive: true});
  cpSync(join(f.root, 'node_modules/undici'), join(extracted, 'node_modules/undici'), {recursive: true});
  const render = () => renderInitialControlPackageOriginal({...f.options,
    destination: extracted, producerPackageRoot: f.destination});
  assert.deepEqual(render(), expected);

  const otherLocal = join(f.root, 'packages/other-local');
  cpSync(f.destination, otherLocal, {recursive: true});
  unlinkSync(peer);
  symlinkSync(otherLocal, peer);
  assert.throws(render, /WrongInitialControlLocalDependency/u);
  unlinkSync(peer);
  symlinkSync(f.destination, peer);
  f.put('node_modules/undici/package.json', JSON.stringify({...undici, version: '7.30.1'}));
  assert.throws(render, /WrongInitialControlDependencyVersion:undici/u);
  rmSync(join(f.root, 'node_modules/undici'), {recursive: true});
  assert.throws(render, /UnpreparedInitialControlDependency:undici/u);
});

test('an extracted Local image rejects a producer peer linked outside the workspace', t => {
  const f = fixture(t);
  f.put('packages/provider-ai-sdk/package.json', JSON.stringify({name: '@actql/provider-ai-sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    peerDependencies: {'@actql/local-node': '0.0.0-development'}}));
  f.put('packages/provider-ai-sdk/index.mjs', 'export const prepared = true;\n');
  const outside = mkdtempSync(join(tmpdir(), 'actql-outside-producer-peer-'));
  t.after(() => rmSync(outside, {recursive: true}));
  cpSync(f.destination, outside, {recursive: true});
  symlinkSync(outside, join(f.root, 'node_modules/@actql/local-node'));
  const render = (producerPackageRoot: string) => renderInitialControlPackageOriginal({...f.options,
    destination: outside, producerPackageRoot});
  assert.throws(() => render(f.destination), /WrongInitialControlLocalDependency/u);
  assert.throws(() => render(outside), /WrongInitialControlLocalDependency/u);
});

test('optional SDK rollback cannot leave dangling package indices in public Node coverage', t => {
  const f = fixture(t); addPublicNode(f, {'@actql/local-node': '0.0.0-development',
    '@actql/provider-ai-sdk': '0.0.0-development'});
  f.put('packages/provider-ai-sdk/package.json', JSON.stringify({name: '@actql/provider-ai-sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    dependencies: {'@actql/missing-original': '0.0.0-development'}}));
  f.put('packages/provider-ai-sdk/index.mjs', 'export const optional = true;\n');
  symlinkSync(join(f.root, 'packages/provider-ai-sdk'), join(f.root, 'node_modules/@actql/provider-ai-sdk'));
  const value = f.read(f.render());
  assert.equal(value.optionalSdkCoverage, 'unprepared');
  assert.equal(value.publicNodeCoverage, 'unprepared');
  assert.equal(value.publicNode, null);
  assert.equal(value.packages.length, 2);
});

test('private root implementation files stay in the ordinary Local and public Node images', t => {
  const f = fixture(t); addPublicNode(f);
  for (const name of ['local-node', 'node']) {
    const file = 'packages/' + name + '/package.json';
    const manifest = JSON.parse(readFileSync(join(f.root, file), 'utf8'));
    manifest.files = [...new Set([...(manifest.files ?? []), 'initial-control-public-dispatch.cjs'])];
    f.put(file, JSON.stringify(manifest));
    f.put('packages/' + name + '/initial-control-public-dispatch.cjs',
      'module.exports=Object.freeze({selectedInitialControlHostPreparation:undefined});\n');
  }
  const first = f.read(f.render());
  const local = first.images.find(value => value.path === 'initial-control-public-dispatch.cjs')!;
  const node = first.publicNode.images.find(value => value.path === 'initial-control-public-dispatch.cjs')!;
  assert.equal(local.sha256, node.sha256);
  f.put('packages/local-node/initial-control-public-dispatch.cjs', 'module.exports={changed:true};\n');
  const second = f.read(f.render());
  assert.notEqual(second.images.find(value => value.path === local.path)!.sha256, local.sha256);
  assert.equal(second.publicNode.images.find(value => value.path === node.path)!.sha256, node.sha256);
  unlinkSync(join(f.destination, 'initial-control-public-dispatch.cjs'));
  assert.throws(f.render, /ENOENT/);
});

test('public Node exact Local version conflicts remain errors rather than absent coverage', t => {
  const f = fixture(t); addPublicNode(f, {'@actql/local-node': '0.0.1'});
  assert.throws(f.render, /WrongInitialControlDependencyVersion:@actql\/local-node/);
});

test('ordinary rendered adapter and runtime bytes produce one deterministic private image Source', t => {
  const f = fixture(t), bytes = f.render(), value = f.read(bytes);
  assert.equal(value.images.length, 6);
  assert.equal(value.hostModule, 'adapters/host-node/embedded-local.mjs');
  assert.equal(value.hostValidator, 'assertInitialControlHostPreparation');
  assert.equal(value.packages.length, 2);
  assert.equal(value.dependencies.length, 2);
  assert.equal(value.optionalSdkCoverage, 'absent');
  assert.equal(value.optionalSdk, null);
  assert.equal(value.images.some(item => item.path === initialControlPackageOriginal), false);
  assert.equal(value.images.find(item => item.path === 'spec/selected.json')!.sha256,
    sha(Buffer.from('{"original":"exact-data"}\n')));
  assert.equal(value.sourceBytes, value.images.reduce((sum, item) => sum + item.bytes, 0));
  assert.equal(value.engine.node, process.versions.node);
  assert.equal(value.engine.platform, process.platform);
  f.options.outputs = new Map([...f.outputs].reverse());
  assert.ok(f.render().equals(bytes));
  assert.equal(bytes.includes(Buffer.from(f.root)), false);
  // Only generated Source/data has been read. No preload, Host or issuer ran.
});

for (const path of ['_build/native/directory-darwin-arm64.node',
  '_build/native/local-files-linux-x64.node']) {
  test(`the private native image ${path} stays separate from UTF8 Source images`, t => {
    const f = fixture(t);
    const native = Buffer.from([0xfe, 0xed, 0xfa, 0xcf, 0xff, 0x00]);
    const descriptor = '_build/native/directory-original.json';
    f.options.nativeOutputs = new Map([[path, native], [descriptor, Buffer.from('{"original":"DATA only"}\n')]]);
    const value = f.read(f.render());
    assert.deepEqual(value.nativeImages, [{path, bytes: native.length, sha256: sha(native)}]);
    assert.equal(value.images.some(item => item.path === path), false);
    assert.equal(value.images.some(item => item.path === descriptor), true);
    f.options.nativeOutputs!.set('_build/native/arbitrary.txt', Buffer.from('not a module'));
    assert.throws(f.render, /InvalidInitialControlNativeImage/);
  });
}

test('the dual-platform original retains both native facts and exact producer engine profiles', t => {
  const f = fixture(t);
  const cohort = {version: 'actql-package-release-cohort/0.1', packageVersion: '0.0.2',
    registry: 'https://registry.npmjs.org/', access: 'public', tag: 'latest',
    packages: ['client-wire', 'sdk', 'local-node', 'node']};
  f.put('release/client-cohort.json', JSON.stringify(cohort));
  const outputs = new Map<string, Buffer>(), targets: {platform: string; arch: string; engine: Omit<Engine, 'eager'>; compatibilityEngine?: Omit<Engine, 'eager'>; original: {platform: string; arch: string; binary: Fact}; originalSource: string; originalSha256: string}[] = [];
  for (const [platform, arch, filename] of [['darwin', 'arm64', 'directory-darwin-arm64.node'],
    ['linux', 'x64', 'local-files-linux-x64.node']] as const) {
    const path = '_build/native/' + filename, bytes = Buffer.from(`Independent ${platform} native DATA`);
    const engine = {node: '22.22.0', v8: 'fixture-v8-' + platform, openssl: 'fixture-openssl',
      platform, arch, libraries: {node: '22.22.0', v8: 'fixture-v8-' + platform, openssl: 'fixture-openssl'}};
    const original = {platform, arch, binary: {path, bytes: bytes.length, sha256: sha(bytes)}};
    const originalSource = JSON.stringify(original, null, 2) + '\n';
    targets.push({platform, arch, engine, original, originalSource, originalSha256: sha(originalSource)});
    outputs.set(path, bytes);
  }
  const descriptor = {version: 'actql-node-directory-native-cohort/0.1',
    source: {packageVersion: cohort.packageVersion}, targets};
  const update = () => outputs.set('_build/native/directory-original.json',
    Buffer.from(JSON.stringify(descriptor)));
  update(); f.options.nativeOutputs = outputs;
  const bytes = f.render(), value = f.read(bytes);
  assert.deepEqual(value.engineProfiles, targets.map(({engine}) => ({engine: {...engine, eager: true},
    ordinaryEngine: {...engine, eager: false}})));
  assert.equal(value.nativeImages.length, 2);
  assert.deepEqual(value.engine, value.engineProfiles[0].engine);
  assert.deepEqual(value.ordinaryEngine, value.engineProfiles[0].ordinaryEngine);
  assert.equal(value.images.find(item => item.path === '_build/native/directory-original.json')!.sha256,
    sha(outputs.get('_build/native/directory-original.json')!));
  f.options.nativeOutputs = new Map([...outputs].reverse());
  assert.deepEqual(f.render(), bytes);

  for (const target of targets) {
    target.compatibilityEngine = {...target.engine, node: '24.21.0', v8: 'fixture-v8-24',
      libraries: {...target.engine.libraries, node: '24.21.0', v8: 'fixture-v8-24'}};
  }
  update(); f.options.nativeOutputs = outputs;
  const compatible = f.read(f.render());
  assert.deepEqual(compatible.engineProfiles, [...value.engineProfiles,
    ...targets.map(({compatibilityEngine}) => ({ordinaryEngine: {...compatibilityEngine, eager: false}}))]);
  assert.deepEqual(compatible.engine, value.engine);
  assert.deepEqual(compatible.ordinaryEngine, value.ordinaryEngine);
  delete targets[1].compatibilityEngine; update();
  assert.throws(f.render, /InvalidInitialControlNativeImage/);
  delete targets[0].compatibilityEngine; update();

  outputs.set('_build/native/local-files-linux-x64.node', Buffer.from('changed native DATA'));
  f.options.nativeOutputs = outputs;
  assert.throws(f.render, /InvalidInitialControlNativeImage/);
  outputs.set('_build/native/local-files-linux-x64.node', Buffer.from('Independent linux native DATA'));
  descriptor.targets = [targets[0], targets[0]]; update();
  assert.throws(f.render, /InvalidInitialControlNativeImage/);
  descriptor.targets = targets; descriptor.source.packageVersion = 'different'; update();
  assert.throws(f.render, /InvalidInitialControlNativeImage/);
});

test('a missing runtime or package manifest preserves source-only issuer absence', t => {
  const f = fixture(t);
  unlinkSync(join(f.destination, '_build/js/release/build/common/common.js'));
  assert.equal(f.render(), f.absent);
  f.put('packages/local-node/_build/js/release/build/common/common.js', 'export const current = true;');
  unlinkSync(join(f.destination, 'package.json'));
  assert.equal(f.render(), f.absent);
});

test('runtime or rewritten adapter changes remain distinct original image facts', t => {
  const f = fixture(t), first = f.read(f.render());
  const path = '_build/js/release/build/common/common.js';
  const changed = 'export const common = "new-independent-runtime";\n';
  f.put('packages/local-node/' + path, changed);
  f.outputs.set('adapters/host-node/embedded-local.mjs', Buffer.from('export function changedHost() {}\n'));
  const second = f.read(f.render());
  assert.equal(second.images.find(item => item.path === path)!.sha256, sha(changed));
  assert.notEqual(first.images.find(item => item.path === path)!.sha256,
    second.images.find(item => item.path === path)!.sha256);
  assert.notEqual(first.images.find(item => item.path === 'adapters/host-node/embedded-local.mjs')!.sha256,
    second.images.find(item => item.path === 'adapters/host-node/embedded-local.mjs')!.sha256);
});

test('aliased runtime and escaped image names never become a selected image original', t => {
  const f = fixture(t), path = join(f.destination, '_build/js/release/build/common/common.js');
  unlinkSync(path);
  symlinkSync(join(f.destination, 'index.mjs'), path);
  assert.throws(f.render, /AliasedInitialControlRuntime/);
  unlinkSync(path);
  f.put('packages/local-node/_build/js/release/build/common/common.js', 'export const x = 1;');
  f.outputs.set('../foreign-source.mjs', Buffer.from('export const x = 2;'));
  assert.throws(f.render, /InvalidInitialControlImage/);
});

test('a required dependency has an exact version and a concrete original package image', t => {
  const f = fixture(t);
  f.put('packages/sdk/package.json', JSON.stringify({name: '@actql/sdk',
    version: '0.0.1', type: 'module', exports: './index.mjs', files: ['index.mjs']}));
  assert.throws(f.render, /WrongInitialControlDependencyVersion:@actql\/sdk/);
  f.put('packages/sdk/package.json', JSON.stringify({name: '@actql/foreign',
    version: '0.0.0-development', files: ['index.mjs']}));
  assert.throws(f.render, /WrongInitialControlDependency/);
});

test('an unresolved external composition remains absent rather than importing Core images by label', t => {
  const f = fixture(t);
  f.inputs.buildInputs = {callerPacketIsNotAnIssuer: true};
  assert.equal(f.render(), f.absent);
});

test('generated recipe reads the actual same manifest rather than a caller-supplied package flag', t => {
  const f = fixture(t), original = readFileSync(join(f.destination, 'package.json'));
  const value = f.read(f.render());
  assert.equal(value.images.find(item => item.path === 'package.json')!.sha256, sha(original));
  assert.equal('operationalAdmission' in value, false);
  assert.equal('capacity' in value, false);
  assert.equal('permission' in value, false);
});

test('unprepared optional SDK coverage does not discard original mandatory package images', t => {
  const f = fixture(t);
  f.put('packages/provider-ai-sdk/package.json', JSON.stringify({name: '@actql/provider-ai-sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    dependencies: {'@actql/not-installed-fixture': '0.0.0-development'}}));
  f.put('packages/provider-ai-sdk/index.mjs', 'export const optional = true;\n');
  const value = f.read(f.render());
  assert.equal(value.packages.length, 2);
  assert.equal(value.dependencies.length, 2);
  assert.equal(value.optionalSdk, null);
  assert.equal(value.optionalSdkCoverage, 'unprepared');
  assert.equal('dependencyCoverage' in value, false);
});

test('prepared optional SDK inventory binds the emitted adapters through the real package files list', t => {
  const f = fixture(t), selected = 'packages/provider-ai-sdk';
  const manifest = JSON.parse(readFileSync(new URL('../' + selected + '/package.json', import.meta.url), 'utf8'));
  f.put(selected + '/package.json', JSON.stringify({...manifest, dependencies: {}, peerDependencies: {}}));
  const generated = '_internal/mistral-chat.mjs';
  const adapters = new Map([
    ['_internal/openai-chat.mjs', 'export const chat = "openai";\n'],
    ['_internal/anthropic-messages.mjs', 'export const messages = "anthropic";\n'],
    ['_internal/google-generate-content.mjs', 'export const generate = "google";\n'],
    [generated, 'export const chat = "mistral";\n'],
  ]);
  for (const [path, source] of adapters) f.put(selected + '/' + path, source);
  const value = f.read(f.render());
  assert.equal(value.optionalSdkCoverage, 'prepared');
  assert(typeof value.optionalSdk === 'number');
  const images = value.packages[value.optionalSdk].images;
  for (const [path, source] of adapters) {
    assert.deepEqual(images.find(image => image.path === path),
      {path, bytes: Buffer.byteLength(source), sha256: sha(source)});
  }
});

test('dependency reuse cannot conceal a foreign exact-version requirement', t => {
  const f = fixture(t);
  f.put('packages/sdk/package.json', JSON.stringify({name: '@actql/sdk',
    version: '0.0.0-development', type: 'module', exports: './index.mjs', files: ['index.mjs'],
    dependencies: {'@actql/client-wire': '0.0.1'}}));
  assert.throws(f.render, /WrongInitialControlDependencyVersion:@actql\/client-wire/);
});

test('an aliased runtime ancestor cannot be mistaken for a regular selected file', t => {
  const f = fixture(t), parent = join(f.destination, '_build/js/release/build');
  const renamed = join(f.destination, '_build/js/release/original-build');
  renameSync(parent, renamed);
  symlinkSync(renamed, parent);
  assert.throws(f.render, /AliasedInitialControlRuntime/);
});

test('an escaped generated module reference cannot mutate any original image or dependency fact', t => {
  const f = fixture(t), module: {exports?: {imageInventory: Inventory}} = {exports: undefined};
  runInNewContext(f.render().toString('utf8'), {module});
  const original = module.exports!.imageInventory;
  const visit = (value: unknown): void => {
    if (value !== null && typeof value === 'object') {
      assert.ok(Object.isFrozen(value));
      for (const child of Object.values(value)) visit(child);
    }
  };
  visit(module.exports);
  assert.equal(Reflect.set(original.images[0], 'sha256', '0'.repeat(64)), false);
  assert.equal(Reflect.set(original.packages[0].images[0], 'bytes', 0), false);
});
