import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {cpSync, mkdtempSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {initialControlImageReader, initialControlPhaseEnvelope}
  from '../../scripts/client-bridge-mirrors.mjs';
import test, {type TestContext} from 'node:test';
import {admitFixtureUndici} from './fixtures/ordinary-undici-custody.fixture.mjs';
import {linkedStartupModule} from './fixtures/linked-startup-policy.fixture.mjs';

type ImageFact = ReturnType<typeof fact> & {npmRelease?: ReturnType<typeof releaseFact>};
type Dependency = {name: string; package?: number; local?: boolean};
type FixturePackage = {name: string; version: string; releaseVersion?: string; images: ImageFact[]; dependencies: Dependency[]};
type FixtureInventory = {
  images: ImageFact[];
  packages: FixturePackage[];
  dependencies: Dependency[];
  optionalSdk: number | null;
  optionalSdkCoverage: 'absent' | 'prepared';
  publicNode: FixturePackage | null;
  publicNodeCoverage: 'absent' | 'prepared';
  localPublicModule: string;
  hostModule: string;
  hostValidator: string;
  localReleaseVersion?: string;
};

const actual = (name: string) => readFileSync(new URL(name, import.meta.url));
const linkedImageReader = linkedStartupModule(initialControlImageReader);
const linkedPhaseEnvelope = linkedStartupModule(initialControlPhaseEnvelope);
const fact = (path: string, bytes: Uint8Array) => ({path, bytes: bytes.length,
  sha256: createHash('sha256').update(bytes).digest('hex')});
const releaseFact = (version: string, bytes: Uint8Array) => {
  const {bytes: length, sha256} = fact('package.json', bytes);
  return {version, bytes: length, sha256};
};
function fixture(t: TestContext, host = 'globalThis.actualHostImageValue="original";export function connectSharedLocal(){};') {
  const directory = mkdtempSync(join(tmpdir(), 'actql-package-image-custody-'));
  t.after(() => rmSync(directory, {recursive: true}));
  const custody = join(directory, 'initial-control-package-custody.cjs');
  for (const name of ['initial-control-package-custody.cjs', 'initial-control-image-loader.cjs']) {
    writeFileSync(join(directory, name), actual(name));
  }
  writeFileSync(join(directory, 'initial-control-image-source.cjs'), linkedImageReader);
  writeFileSync(join(directory, 'initial-control-phase-envelope.cjs'), linkedPhaseEnvelope);
  const root = join(directory, 'local');
  const sources = {'package.json': Buffer.from(JSON.stringify({name: '@actql/local-node', type: 'module', exports: './index.mjs'})),
    'index.mjs': Buffer.from('globalThis.localPublicInitializations=(globalThis.localPublicInitializations??0)+1;export const originalLocal="original-local-public";'),
    'shared-local-host.mjs': Buffer.from(host),
    'spec/local-check-environment.json': Buffer.from('{"original":"asset"}\n')};
  for (const [path, bytes] of Object.entries(sources)) {
    mkdirSync(dirname(join(root, path)), {recursive: true}); writeFileSync(join(root, path), bytes);
  }
  const inventory: FixtureInventory = {images: Object.entries(sources).map(([path, bytes]) => fact(path, bytes)),
    packages: [], dependencies: [], optionalSdk: null, optionalSdkCoverage: 'absent',
    publicNode: null, publicNodeCoverage: 'absent', localPublicModule: 'index.mjs',
    hostModule: 'shared-local-host.mjs', hostValidator: 'connectSharedLocal'};
  function run(body: string, before = '', afterCapture = '', tweak?: (selected: FixtureInventory) => void,
    initialize = true, sdkSelection?: unknown) {
    const selected = structuredClone(inventory); tweak?.(selected);
    if (!selected.dependencies.some(entry => entry.name === 'undici')) {
      admitFixtureUndici({directory, root}).include(selected);
    }
    const preload = join(directory, 'preload.cjs'), entry = join(directory, 'entry.mjs');
    const selector = 'captureOrdinaryInitialControlPackageCustody';
    writeFileSync(preload, [before,
      'const {readVerifiedSdkImages,readVerifiedSdkPreparation,'+selector+'}=require('+JSON.stringify(custody)+');',
      'const root='+JSON.stringify(root)+', inventory='+JSON.stringify(selected)+';',
      'globalThis.readVerifiedSdkImages=readVerifiedSdkImages;globalThis.readVerifiedSdkPreparation=readVerifiedSdkPreparation;',
      'globalThis.packageImageCustody='+selector+'(inventory,root,'+JSON.stringify(entry)+
        ','+(JSON.stringify(sdkSelection) ?? 'undefined')+');',
      afterCapture,
      initialize ? 'globalThis.originalHostNamespace=packageImageCustody.initializeHostNamespace();' : '',
    ].join('\n'));
    writeFileSync(entry, 'import "./preload.cjs";\n' + body);
    const result = spawnSync(process.execPath, [entry], {
      cwd: directory, env: {PATH: process.env.PATH}, encoding: 'utf8', timeout: 30000});
    assert.equal(result.error, undefined); return result;
  }
  return {directory, root, inventory, sources, run, custody};
}

// Real same-FD reads and Node loader/compilation; the small Host namespace is
// an explicit fixture, not the complete installed Host, original operational
// issuer, public consumer, numerical funding or all-history loader proof.
test('package custody loads the same captured Host Source and immutable asset before entry', t => {
  const f = fixture(t);
  const result = f.run([
    'import assert from "node:assert/strict";',
    'assert.equal(actualHostImageValue,"original");',
    'assert.equal(typeof originalHostNamespace.connectSharedLocal,"function");',
    'assert.equal(packageImageCustody.readAsset("spec/local-check-environment.json"),\'{"original":"asset"}\\n\');',
    'packageImageCustody.assertCurrent();',
    'assert.equal(packageImageCustody.begin,undefined);',
  ].join('\n'), '', [
    'require("node:fs").writeFileSync(require("node:path").join(root,"shared-local-host.mjs"),',
    ' "throw new Error(\\"ReplacementMustNotCompile\\")");',
  ].join('\n'));
  assert.equal(result.status, 0, result.stderr);
});

test('a mismatched captured package image refuses before Host and entry compilation', t => {
  const f = fixture(t), result = f.run('throw new Error("EntryMustNotRun");', '', '', inventory => {
    inventory.images.find(item => item.path.endsWith('shared-local-host.mjs'))!.sha256 = '0'.repeat(64);
  });
  assert.notEqual(result.status, 0); assert.match(result.stderr, /InitialControlImageChanged/);
  assert.doesNotMatch(result.stderr, /EntryMustNotRun/);
});

test('uncaptured Host dependencies cannot acquire package-image coverage', t => {
  const f = fixture(t, 'import "./foreign.mjs";export function connectSharedLocal(){};');
  writeFileSync(join(f.root, 'foreign.mjs'), 'globalThis.foreignWasCompiled=true;');
  const result = f.run('throw new Error("EntryMustNotRun");');
  assert.notEqual(result.status, 0); assert.match(result.stderr, /UncapturedInitialControlImage/);
  assert.doesNotMatch(result.stderr, /EntryMustNotRun/);
});

test('selected dependency graph uses the actual resolved original package Sources', t => {
  const f = fixture(t, 'import dependency from "selected-dependency";globalThis.actualHostImageValue=dependency.value;export function connectSharedLocal(){};');
  const sources = {'package.json': Buffer.from(JSON.stringify({name: 'selected-dependency', version: '1.0.0', main: './index.cjs'})),
    'index.cjs': Buffer.from('module.exports={value:"original-dependency"};')};
  const directory = join(f.root, 'node_modules/selected-dependency'); mkdirSync(directory, {recursive: true});
  for (const [path, bytes] of Object.entries(sources)) writeFileSync(join(directory, path), bytes);
  const result = f.run([
    'import assert from "node:assert/strict";',
    'assert.equal(actualHostImageValue,"original-dependency");packageImageCustody.assertCurrent();',
  ].join('\n'), '',
    'require("node:fs").writeFileSync('+JSON.stringify(join(directory, 'index.cjs'))+',"throw new Error(\\"ReplacementMustNotCompile\\")");',
    inventory => {
      inventory.dependencies = [{name: 'selected-dependency', package: 0}];
      inventory.packages = [{name: 'selected-dependency', version: '1.0.0',
        images: Object.entries(sources).map(([path, bytes]) => fact(path, bytes)), dependencies: []}];
    });
  assert.equal(result.status, 0, result.stderr);
});

test('an import uses the named dependency edge of its own captured package', t => {
  const f = fixture(t, [
    'import {readResource} from "fixture-owner";',
    'export {readResource};',
    'export const readUnselected = () => import("@fixture/resource/value");',
    'export function connectSharedLocal(){};',
  ].join('\n'));
  function install(name: string, main: string, exports: string | Record<string, string>, dependencies = {}) {
    const directory = join(f.root, 'node_modules', name);
    mkdirSync(directory, {recursive: true});
    const files = {'package.json': Buffer.from(JSON.stringify({name, version: '1.0.0', exports, dependencies})),
      'index.mjs': Buffer.from(main)};
    for (const [path, bytes] of Object.entries(files)) writeFileSync(join(directory, path), bytes);
    return Object.entries(files).map(([path, bytes]) => fact(path, bytes));
  }
  const owner = install('fixture-owner', 'export const readResource = () => import("@fixture/resource/value");',
    './index.mjs', {'@fixture/resource': '1.0.0'});
  const resource = install('@fixture/resource', 'export const value = "declared-resource";',
    {'.': './index.mjs', './value': './index.mjs'});
  const result = f.run([
    'import assert from "node:assert/strict";',
    'assert.equal((await originalHostNamespace.readResource()).value,"declared-resource");',
    'await assert.rejects(originalHostNamespace.readUnselected(),{code:"UncapturedInitialControlDependency"});',
    'packageImageCustody.assertCurrent();',
  ].join('\n'), '', '', inventory => {
    inventory.dependencies = [{name:'fixture-owner', package:0}];
    inventory.packages = [{name:'fixture-owner', version:'1.0.0', images:owner,
      dependencies:[{name:'@fixture/resource', package:1}]},
    {name:'@fixture/resource', version:'1.0.0', images:resource, dependencies:[]}];
  });
  assert.equal(result.status, 0, result.stderr);
});

test('a package identity mismatch refuses even when its captured files match the DATA facts', t => {
  const f = fixture(t), directory = join(f.root, 'node_modules/selected-dependency');
  mkdirSync(directory, {recursive: true});
  const sources = {'package.json': Buffer.from(JSON.stringify({name: 'selected-dependency', version: '1.0.0', main: './index.cjs'})),
    'index.cjs': Buffer.from('module.exports={};')};
  for (const [path, bytes] of Object.entries(sources)) writeFileSync(join(directory, path), bytes);
  const result = f.run('throw new Error("EntryMustNotRun");', '', '', inventory => {
    inventory.dependencies = [{name: 'selected-dependency', package: 0}];
    inventory.packages = [{name: 'selected-dependency', version: '2.0.0',
      images: Object.entries(sources).map(([path, bytes]) => fact(path, bytes)), dependencies: []}];
  });
  assert.notEqual(result.status, 0); assert.match(result.stderr, /InitialControlPackageImageChanged/);
  assert.doesNotMatch(result.stderr, /EntryMustNotRun/);
});

test('failed namespace initialization keeps the same original cause and never recompiles or retries', t => {
  const f = fixture(t, 'globalThis.initializations=(globalThis.initializations??0)+1;throw originalInitializationCause;export function connectSharedLocal(){};');
  const result = f.run([
    'import assert from "node:assert/strict";',
    'assert.equal(firstInitializationCause,originalInitializationCause);',
    'assert.equal(secondInitializationCause,originalInitializationCause);',
    'assert.equal(initializations,1);',
    'assert.equal(secondInitializationCause.cleanupHandle,originalInitializationCause.cleanupHandle);',
    'assert.equal(secondInitializationCause.cleanupHandle.status().pending,true);',
  ].join('\n'),
    'globalThis.originalInitializationCause=Object.freeze(Object.assign(new Error("OriginalNamespaceFailure"),{cleanupHandle:Object.freeze({status(){return{pending:true};},retry(){throw new Error("DoNotRetryOriginalDuty");}})}));',
    [
      'try{packageImageCustody.initializeHostNamespace();}catch(cause){globalThis.firstInitializationCause=cause;}',
      'try{packageImageCustody.initializeHostNamespace();}catch(cause){globalThis.secondInitializationCause=cause;}',
    ].join('\n'), undefined, false);
  assert.equal(result.status, 0, result.stderr);
});

test('ordinary external adapters share only the exact installed dependency under their own locks', t => {
  const f = fixture(t);
  const undici = admitFixtureUndici(f).include(f.inventory);
  function install(name: string, sources: Record<string, string>) {
    const directory = join(f.directory, 'node_modules', name);
    mkdirSync(directory, {recursive: true});
    return Object.entries(sources).map(([path, source]) => {
      const bytes = Buffer.from(source);
      const file = join(directory, path);
      mkdirSync(dirname(file), {recursive: true});
      writeFileSync(file, bytes);
      return fact(path, bytes);
    });
  }
  const sdkName = 'external-language-model';
  const sdk = install(sdkName, {
    'package.json': JSON.stringify({name: sdkName, version: '1.0.0', exports: './index.mjs'}),
    'index.mjs': 'export function build() {return "same physical SDK";}',
  });
  const selected = ['independent-adapter-one', 'independent-adapter-two', 'adapter-with-wrong-lock'].map((name, index) => {
    const images = install(name, {
      'package.json': JSON.stringify({name, version: '1.0.0', exports: './index.mjs',
        dependencies: {[sdkName]: '1.0.0'}}),
      'npm-shrinkwrap.json': JSON.stringify({lockfileVersion: 3, packages: {
        '': {name, version: '1.0.0'}, ['node_modules/' + sdkName]: {version: index === 2 ? '2.0.0' : '1.0.0'},
      }}),
      'index.mjs': 'import {build} from "external-language-model";' +
        'globalThis.externalAdapterStarts=(globalThis.externalAdapterStarts??0)+1; export const factory = build;',
    });
    const image = (source: ImageFact, packageName: string) => ({path: source.path, packageName,
      version: '1.0.0', cid: 'sha256:' + source.sha256});
    return {adapter: image(images[2], name), lock: image(images[1], name), sdk: image(sdk[1], sdkName),
      packageImages: [{name, version: '1.0.0', images, dependencies: [{name: sdkName, package: 1}]},
        {name: sdkName, version: '1.0.0', images: sdk, dependencies: []}]};
  });
  const sharedAdapter = '@actql/provider-ai-sdk';
  const sharedPhysical = 'export function prepareSharedRegisteredSdkCall(){return "original physical port";}';
  f.inventory.optionalSdk = f.inventory.packages.push({name: sharedAdapter,
    version: '1.0.0', images: install(sharedAdapter, {
      'package.json': JSON.stringify({name: sharedAdapter, version: '1.0.0', type: 'module',
        main: './index.mjs', dependencies: {undici: '7.30.0'},
        peerDependencies: {'@actql/local-node': '1.0.0'}}),
      'index.mjs': 'export {prepareSharedRegisteredSdkCall} from "./_internal/shared-registered-call.mjs";',
      '_internal/shared-registered-call.mjs': sharedPhysical,
    }), dependencies: [{name: 'undici', package: undici}, {name: '@actql/local-node', local: true}],
  }) - 1;
  f.inventory.optionalSdkCoverage = 'prepared';
  const entry = join(f.directory, 'ordinary-entry.mjs');
  writeFileSync(entry, [
    'import assert from "node:assert/strict";',
    'import {createRequire} from "node:module";',
    'const custody=createRequire(import.meta.url)(' + JSON.stringify(f.custody) + ');',
    'function freeze(value){if(value !== null && typeof value === "object"){for(const member of Object.values(value))freeze(member);Object.freeze(value);}return value;}',
    'const inventory=freeze(' + JSON.stringify(f.inventory) + ');',
    'const registrations=freeze(' + JSON.stringify(selected) + ');',
    'const bad=freeze({...registrations[0],lock:{...registrations[0].lock,cid:"sha256:"+"0".repeat(64)}});',
    'const open=choices=>custody.captureOrdinaryInitialControlPackageCustody(inventory,' + JSON.stringify(f.root) +
      ',process.argv[1],choices);',
    'assert.throws(()=>open([bad]),{code:"InvalidInstalledModelSdkInstallation"});',
    'assert.throws(()=>open([registrations[2]]),{code:"InvalidInstalledModelSdkInstallation"});',
    'assert.equal(globalThis.externalAdapterStarts,undefined);',
    'const selected=open(registrations.slice(0,2));',
    'assert.equal(globalThis.externalAdapterStarts,undefined);',
    'const a=custody.readVerifiedSdkImages(selected,registrations[0]);',
    'const b=custody.readVerifiedSdkImages(selected,registrations[1]);',
    'assert.equal(a.sdk,b.sdk);',
    'assert.equal(a.adapter.factory,b.adapter.factory);',
    'assert.notEqual(a.adapter,b.adapter);',
    'assert.equal(globalThis.externalAdapterStarts,2);',
    'assert.equal(a.sdk.build(),"same physical SDK");',
    'selected.initializeHostNamespace(); selected.assertCurrent();',
    'const preparation=custody.readVerifiedSdkPreparation(selected);',
    'assert.equal(preparation,(await import("@actql/provider-ai-sdk")).prepareSharedRegisteredSdkCall);',
    'assert.equal(preparation(),"original physical port");',
  ].join('\n'));
  const result = spawnSync(process.execPath, [entry], {cwd: f.directory, env: {PATH: process.env.PATH},
    encoding: 'utf8', timeout: 30000});
  assert.equal(result.error, undefined);
  assert.equal(result.status, 0, result.stderr);
});

const sharedImageSource = 'exports.value="captured-local-shared";';
function selectPreparedOptionalSdk(inventory: FixtureInventory) {
  const image = (name: string, dependencies: Dependency[] = []): FixturePackage => {
    const manifest = Buffer.from(JSON.stringify({name, version: '1.0.0', main: './index.cjs'}));
    return {name, version: '1.0.0', images: [fact('package.json', manifest),
      fact('index.cjs', Buffer.from(sharedImageSource))], dependencies};
  };
  inventory.optionalSdk = 0;
  inventory.optionalSdkCoverage = 'prepared';
  inventory.packages = [image('@actql/provider-ai-sdk', [
    {name: '@fixture/sdk-only', package: 1}, {name: '@fixture/shared', package: 2},
  ]), image('@fixture/sdk-only'), image('@fixture/shared')];
}

test('ordinary Local uses its own shared image with a prepared but uninstalled SDK graph', t => {
  const f = fixture(t, 'import {value} from "@fixture/shared";globalThis.actualHostImageValue=value;' +
    'export function connectSharedLocal(){};');
  const undici = admitFixtureUndici(f);
  const shared = join(f.directory, 'node_modules/@fixture/shared');
  mkdirSync(shared, {recursive: true});
  writeFileSync(join(shared, 'package.json'), JSON.stringify({name: '@fixture/shared', version: '1.0.0', main: './index.cjs'}));
  writeFileSync(join(shared, 'index.cjs'), sharedImageSource);
  const cid = 'sha256:' + fact('index.cjs', Buffer.from(sharedImageSource)).sha256;
  const code = [
    'import assert from "node:assert/strict";',
    'assert.equal(actualHostImageValue,"captured-local-shared");',
    'const foreign={packageName:"@fixture/shared",version:"1.0.0",path:"index.cjs",cid:' + JSON.stringify(cid) + '};',
    'assert.throws(()=>readVerifiedSdkImages(packageImageCustody,{adapter:foreign,sdk:foreign,lock:foreign}),' +
      '{code:"InitialControlSdkImageUnavailable"});',
    'packageImageCustody.assertCurrent();',
  ].join('\n');
  const graph = (selected: FixtureInventory) => {
    selectPreparedOptionalSdk(selected);
    selected.dependencies = [{name: '@fixture/shared', package: 2}];
    undici.include(selected);
  };
  const missing = f.run(code, '', '', graph, true);
  assert.equal(missing.status, 0, missing.stderr);
  // If either optional package is resolved, this physical package metadata
  // refuses immediately. The same Local original remains available.
  for (const name of ['@actql/provider-ai-sdk', '@fixture/sdk-only']) {
    const optional = join(f.directory, 'node_modules', name);
    mkdirSync(optional, {recursive: true});
    writeFileSync(join(optional, 'package.json'), '{');
  }
  const unusable = f.run(code, '', '', graph, true);
  assert.equal(unusable.status, 0, unusable.stderr);

  writeFileSync(join(shared, 'index.cjs'), sharedImageSource.replace('local', 'fake!'));
  const changed = f.run('throw Error("UnreachableConsumer");', '', '', graph, true);
  assert.notEqual(changed.status, 0);
  assert.match(changed.stderr, /code: 'InitialControlImageChanged'/u);
  assert.doesNotMatch(changed.stderr, /UnreachableConsumer/u);
});

test('ordinary Local refuses dangling or unowned optional SDK graph members without resolving a package', t => {
  const f = fixture(t);
  const undici = admitFixtureUndici(f);
  for (const mutate of [
    (data: FixtureInventory) => { data.packages[0].dependencies[0].package = 99; },
    (data: FixtureInventory) => { data.packages[0].dependencies[0].name = '@foreign/name'; },
    (data: FixtureInventory) => { data.packages.push({...data.packages[1], name: '@foreign/unreachable'}); },
  ]) {
    const result = f.run('throw Error("UnreachableConsumer");', '', '', inventory => {
      selectPreparedOptionalSdk(inventory);
      undici.include(inventory);
      mutate(inventory);
    }, true);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /InvalidInitialControlPackageImage/u);
    assert.doesNotMatch(result.stderr, /Cannot find module|UnreachableConsumer/u);
  }
});

test('ordinary Local seals the pinned Undici and both real llhttp original buffers before entry', t => {
  const f = fixture(t);
  const undici = admitFixtureUndici(f);
  const parserPaths = ['lib/llhttp/llhttp-wasm.js', 'lib/llhttp/llhttp_simd-wasm.js'];
  const body = [
    'import assert from "node:assert/strict";',
    'import {createRequire} from "node:module";',
    'const originalRequire = createRequire(import.meta.url);',
    'const loaded = originalRequire.cache[originalRequire.resolve("undici")];',
    'assert.equal(loaded?.loaded, true);',
    'assert.equal(typeof loaded.exports.Client, "function");',
    'const transport = originalRequire("@actql/local-node/_internal/model-http-transport");',
    'assert.equal(typeof transport.createOriginalUndiciFetch, "function");',
    'assert.equal(typeof transport.prepareOriginalUndiciFetch, "function");',
    'for (const path of ' + JSON.stringify(parserPaths) + ') {',
    '  const filename = originalRequire.resolve("undici/" + path);',
    '  const parser = originalRequire.cache[filename];',
    '  assert.equal(parser?.loaded, true);',
    '  assert.equal(Object.getOwnPropertyDescriptor(parser, "exports").writable, false);',
    '  assert.deepEqual([...parser.exports.subarray(0, 4)], [0, 97, 115, 109]);',
    '  assert.equal(originalRequire(filename), parser.exports);',
    '}',
    'packageImageCustody.assertCurrent();',
  ].join('\n');
  const accepted = f.run(body, '', '', undici.include, true);
  assert.equal(accepted.status, 0, accepted.stderr);
  for (const omitted of parserPaths) {
    const refused = f.run('throw Error("UnreachableConsumer");', '', '', inventory => {
      const index = undici.include(inventory);
      inventory.packages[index].images = inventory.packages[index].images.filter(image => image.path !== omitted);
    }, true);
    assert.notEqual(refused.status, 0);
    assert.match(refused.stderr, /code: 'InitialControlLocalTransportImageUnavailable'/u);
    assert.doesNotMatch(refused.stderr, /UnreachableConsumer/u);
  }
});

test('ordinary SDK startup bounds registrations and aggregate routes on first and cached selection', t => {
  const {f, include, selection: [images]} = ordinarySdkFixture(t);
  const inventory = structuredClone(f.inventory);
  include(inventory);
  const receiver = join(f.root, 'adapters', 'host-node');
  mkdirSync(receiver, {recursive: true});
  for (const name of ['initial-control-package-custody.cjs', 'initial-control-image-loader.cjs',
    'initial-control-image-source.cjs', 'initial-control-phase-envelope.cjs']) {
    cpSync(join(f.directory, name), join(receiver, name));
  }
  writeFileSync(join(receiver, 'host-journal-native-image.cjs'), actual('host-journal-native-image.cjs'));
  const ordinaryEngine = {node: process.versions.node, v8: process.versions.v8, openssl: process.versions.openssl,
    platform: process.platform, arch: process.arch, eager: false, libraries: {...process.versions}};
  writeFileSync(join(receiver, 'initial-control-package-original.cjs'),
    'exports.imageInventory=' + JSON.stringify({...inventory, ordinaryEngine, nativeImages: []}) + ';');
  const entry = join(f.directory, 'registration.cjs');
  writeFileSync(entry, `
    const assert = require('node:assert/strict');
    const {prepareOrdinaryModelSdkInstallation: prepare, ordinaryModelSdkInstallation: selected} =
      require('./local/adapters/host-node/initial-control-package-custody.cjs');
    const images = ${JSON.stringify(images)};
    const {freeze} = Object;
    const adapter = freeze(images.adapter), lock = freeze(images.lock);
    const sdk = freeze({...images.sdk, exportName: 'sdkOriginal'});
    const structuredCapability = freeze({operation:'structured_generate', adapter:'supported', model:'supported'});
    const registration = (providerId, count) => freeze({providerId, adapter, sdk, lock, defaultSelector: '0',
      routes: freeze(Array.from({length:count}, (_, i) => freeze({selector:String(i), modelId:'model',
        apiMode:'chat', endpoint:'https://example.org/', structuredCapability, providerOptions:freeze({})})))});
    const expectRefused = source => assert.throws(() => prepare(source), {code:'InvalidInstalledModelSdkInstallation'});
    const first = registration('first', 33), second = registration('second', 32);
    const split = freeze([first, registration('last', 31)]);
    const full = freeze(Array.from({length:64}, (_, i) => registration(String(i), 1)));
    const accept = source => {
      prepare(source);
      const current = selected(source);
      assert.equal(current.verifiedSdkInstallations.size, source.length);
      for (const original of source) assert.equal(current.verifiedSdkInstallations.get(original.providerId), original);
      prepare(source);
      assert.equal(selected(source), current);
    };
    expectRefused(freeze([]));
    expectRefused(freeze([...full, registration('excess', 1)]));
    expectRefused(freeze([registration('large', 65)]));
    expectRefused(freeze([first, registration('first', 1)]));
    expectRefused(freeze([registration('', 1)]));
    expectRefused(freeze([registration('a'.repeat(257), 1)]));
    expectRefused(freeze([freeze({...first, packageImages:freeze([])})]));
    const external = freeze({...adapter, packageName:'external'});
    expectRefused(freeze([freeze({...first, adapter:external})]));
    const graph = () => freeze([freeze({name:'external', version:'1', images:freeze([]), dependencies:freeze([])})]);
    expectRefused(freeze([freeze({...first, adapter:external, packageImages:graph()}),
      freeze({...registration('other', 1), adapter:external, packageImages:graph()})]));
    expectRefused(freeze([registration('fresh', 33), registration('excess', 32)]));
    expectRefused([first]);
    expectRefused(new Proxy(split, {get() {throw Error('proxy read');}}));
    expectRefused(freeze([freeze({...first, routes:new Proxy(first.routes, {get() {throw Error('route proxy read');}})})]));
    const getter = freeze({...first, get routes() {throw Error('getter read');}});
    expectRefused(freeze([getter]));
    assert.equal(globalThis.actualHostImageValue, undefined);
    if (process.argv[2] === 'full') accept(full);
    accept(split);
    accept(freeze([second]));
    expectRefused(freeze([first, second]));
    accept(freeze([registration('single', 64)]));
    accept(full);
    assert.equal(globalThis.actualHostImageValue, 'original');
  `);
  for (const initial of ['full', 'split']) {
    const result = spawnSync(process.execPath, [entry, initial], {cwd: f.directory,
      env: {PATH: process.env.PATH}, encoding: 'utf8', timeout: 30000});
    assert.equal(result.error, undefined);
    assert.equal(result.status, 0, result.stderr);
  }
});

function ordinarySdkFixture(t: TestContext) {
  const f = fixture(t);
  const undici = admitFixtureUndici(f);
  const directory = join(f.directory, 'node_modules/@actql/provider-ai-sdk');
  mkdirSync(directory, {recursive: true});
  const adapterName = '@actql/provider-ai-sdk', sdkName = '@fixture/sdk';
  const sdkDirectory = join(f.directory, 'node_modules', sdkName);
  mkdirSync(sdkDirectory, {recursive: true});
  const files = {
    'package.json': JSON.stringify({name: adapterName, version: '1.0.0', type: 'module', main: './index.mjs',
      dependencies: {undici: '7.30.0', [sdkName]: '1.0.0'},
      peerDependencies: {'@actql/local-node': '1.0.0'}}),
    'index.mjs': 'export {prepareSharedRegisteredSdkCall as selectedPhysicalPort} from "./_internal/shared-registered-call.mjs";',
    '_internal/shared-registered-call.mjs': 'export function prepareSharedRegisteredSdkCall(){return "owned-physical-port";}',
    'adapter.mjs': 'import {createRequire} from "node:module";const originalRequire=createRequire(import.meta.url);' +
      'export function original(){return originalRequire("@actql/local-node/_internal/model-http-transport");}',
    'npm-shrinkwrap.json': '{}',
  };
  const sdkFiles = {
    'package.json': JSON.stringify({name: sdkName, version: '1.0.0', type: 'module', main: './index.mjs'}),
    'index.mjs': 'export const sdkOriginal = true;',
  };
  function images(root: string, originals: Record<string, string>) {
    return Object.entries(originals).map(([path, bytes]) => {
      mkdirSync(dirname(join(root, path)), {recursive: true});
      writeFileSync(join(root, path), bytes);
      return fact(path, Buffer.from(bytes));
    });
  }
  const adapterImages = images(directory, files), sdkImages = images(sdkDirectory, sdkFiles);
  const select = (packageName: string, original: ImageFact) => ({
    packageName, version: '1.0.0', path: original.path, cid: 'sha256:' + original.sha256,
  });
  const selection = [{adapter: select(adapterName, adapterImages[3]), sdk: select(sdkName, sdkImages[1]),
    lock: select(adapterName, adapterImages[4])}];
  const include = (inventory: FixtureInventory, separateRoot = false) => {
    let index = undici.include(inventory);
    if (separateRoot) index = inventory.packages.push({...inventory.packages[index]}) - 1;
    const sdkIndex = inventory.packages.push({name: sdkName, version: '1.0.0',
      images: sdkImages, dependencies: []}) - 1;
    inventory.optionalSdk = inventory.packages.push({name: adapterName, version: '1.0.0',
      images: adapterImages, dependencies: [{name: 'undici', package: index}, {name: sdkName, package: sdkIndex},
        {name: '@actql/local-node', local: true}]}) - 1;
    inventory.optionalSdkCoverage = 'prepared';
  };
  return {f, undici, directory, selection, include};
}

test('a selected ordinary SDK must use the same original Undici root as Local', t => {
  const {f, undici, directory, selection, include} = ordinarySdkFixture(t);
  const readSdk = 'globalThis.sdkOriginal=readVerifiedSdkImages(packageImageCustody,' +
    JSON.stringify(selection[0]) + ');';
  const body = [
    'import assert from "node:assert/strict";',
    'import {createRequire} from "node:module";',
    'assert.equal(sdkOriginal.sdk.sdkOriginal, true);',
    'assert.equal(sdkOriginal.adapter.original(), createRequire(import.meta.url)("@actql/local-node/_internal/model-http-transport"));',
    'const physical=readVerifiedSdkPreparation(packageImageCustody);',
    'assert.equal(physical,(await import("@actql/provider-ai-sdk")).selectedPhysicalPort);',
    'assert.equal(physical(),"owned-physical-port");',
    'assert.throws(()=>readVerifiedSdkPreparation({}),{code:"InitialControlSdkImageUnavailable"});',
    'packageImageCustody.assertCurrent();',
  ].join('\n');
  for (const duplicate of [false, true]) {
    const accepted = f.run(body, '', readSdk, inventory => include(inventory, duplicate),
      true, selection);
    assert.equal(accepted.status, 0, accepted.stderr);
  }
  for (const changed of [
    (original: FixturePackage) => {original.images[0]!.sha256 = '0'.repeat(64);},
    (original: FixturePackage) => {original.version = '7.30.1';},
    (original: FixturePackage) => {original.dependencies.push({name: '@fixture/foreign', package: 0});},
  ]) {
    const unauthorized = f.run('throw Error("UnreachableConsumer");', '', '', inventory => {
      include(inventory, true);
      const binding = inventory.packages[inventory.optionalSdk!]?.dependencies.find(edge => edge.name === 'undici');
      assert(typeof binding?.package === 'number');
      const alias = binding.package, original = inventory.packages[alias];
      assert(original);
      const replacement = {...original, images: structuredClone(original.images), dependencies: [...original.dependencies]};
      changed(replacement);
      inventory.packages[alias] = replacement;
    }, true, selection);
    assert.notEqual(unauthorized.status, 0);
    assert.match(unauthorized.stderr, /code: 'InitialControlPackageImageChanged'/u);
    assert.doesNotMatch(unauthorized.stderr, /UnreachableConsumer/u);
  }
  mkdirSync(join(directory, 'node_modules'), {recursive: true});
  cpSync(undici.original, join(directory, 'node_modules/undici'), {recursive: true});
  const refused = f.run('throw Error("UnreachableConsumer");', '', '', inventory => include(inventory, true),
    true, selection);
  assert.notEqual(refused.status, 0);
  assert.match(refused.stderr, /code: 'InvalidInstalledModelSdkInstallation'/u);
  assert.doesNotMatch(refused.stderr, /UnreachableConsumer/u);
});

test('an ordinary released package alias retains both manifest variants and the same physical dependencies', t => {
  const f = fixture(t);
  const undici = admitFixtureUndici(f).include(f.inventory);
  const module = Buffer.from('export const original=true;');
  const releaseVersion = '1.0.1', version = '1.0.0';
  const manifest = (name: string, dependencies: Record<string, string>) =>
    ({name, type: 'module', exports: './index.mjs', version, dependencies});
  const bytes = (value: unknown) => Buffer.from(JSON.stringify(value));
  const existingLocal = JSON.parse(readFileSync(join(f.root, 'package.json'), 'utf8'));
  const localManifest = {...existingLocal, version,
    dependencies: {...existingLocal.dependencies, '@fixture/left': releaseVersion, '@fixture/right': releaseVersion}};
  const publishedLocal = bytes({...localManifest, version: releaseVersion});
  f.inventory.localReleaseVersion = releaseVersion;
  f.inventory.images = f.inventory.images.map(item => item.path === 'package.json'
    ? {...fact('package.json', bytes(localManifest)), npmRelease: releaseFact(releaseVersion, publishedLocal)} : item);
  writeFileSync(join(f.root, 'package.json'), publishedLocal);

  function add(name: string, deps: Dependency[], dependencies: Record<string, string>) {
    const directory = join(f.directory, 'node_modules', name);
    mkdirSync(directory, {recursive: true});
    const declared = manifest(name, dependencies), released = bytes({...declared, version: releaseVersion});
    writeFileSync(join(directory, 'package.json'), released);
    writeFileSync(join(directory, 'index.mjs'), module);
    return f.inventory.packages.push({name, version, releaseVersion, dependencies: deps,
      images: [{...fact('package.json', bytes(declared)), npmRelease: releaseFact(releaseVersion, released)},
        fact('index.mjs', module)]}) - 1;
  }
  const name = '@fixture/shared';
  const original = add(name, [{name: 'undici', package: undici}], {'undici': '7.30.0'});
  const alias = f.inventory.packages.push(structuredClone(f.inventory.packages[original]!)) - 1;
  for (const [nameOfParent, selected] of [['@fixture/left', original], ['@fixture/right', alias]] as const) {
    const index = add(nameOfParent, [{name, package: selected}], {[name]: releaseVersion});
    f.inventory.dependencies.push({name: nameOfParent, package: index});
  }

  const accepted = f.run('packageImageCustody.assertCurrent();', '', '', undefined, true);
  assert.equal(accepted.status, 0, accepted.stderr);
  for (const changed of [
    (record: FixturePackage) => {record.images[0]!.npmRelease!.sha256 = 'f'.repeat(64);},
    (record: FixturePackage) => {record.releaseVersion = '1.0.2';},
    (record: FixturePackage) => {record.dependencies[0]!.name = '@fixture/unselected';},
  ]) {
    const refused = f.run('throw Error("UnreachableConsumer");', '', '',
      inventory => changed(inventory.packages[alias]!), true);
    assert.notEqual(refused.status, 0);
    assert.match(refused.stderr, /code: 'InitialControlPackageImageChanged'/u);
    assert.doesNotMatch(refused.stderr, /UnreachableConsumer/u);
  }
});
