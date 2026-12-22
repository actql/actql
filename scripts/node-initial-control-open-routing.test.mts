// Actual ordinary public facade with an explicit Local provider fixture.
// This establishes option routing, not an operational Host positive.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdir, readFile, symlink, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test, {type TestContext} from 'node:test';
import {createOwnedScratch} from './owned-scratch.mjs';

type FixtureLocalOptions = {
  profile?: string;
  installation: {directory: string; resolveSourceSecret?: () => string};
};

const root = fileURLToPath(new URL('../', import.meta.url));
async function facade(t: TestContext) {
  const scratch = await createOwnedScratch({parent: join(root, '_build'),
    prefix: 'node-initial-open-', label: 'public omitted-open dispatch component'});
  const packages = join(scratch.path, 'node_modules/@actql');
  const node = join(packages, 'node'), local = join(packages, 'local-node');
  await mkdir(node, {recursive: true}); await mkdir(local, {recursive: true});
  for (const file of ['index.mjs', 'package.json']) {
    await copyFile(join(root, 'packages/node', file), join(node, file));
    assert.deepEqual(await readFile(join(node, file)), await readFile(join(root, 'packages/node', file)));
  }
  await symlink(join(root, 'packages/sdk'), join(packages, 'sdk'), 'dir');
  await writeFile(join(local, 'package.json'), JSON.stringify({name: '@actql/local-node',
    type: 'module', exports: {'.': './index.mjs',
      './_internal/compile-cache': './adapters/host-node/compile-cache.mjs'}}));
  await mkdir(join(local, 'adapters/host-node'), {recursive: true});
  await copyFile(join(root, 'adapters/host-node/compile-cache.mjs'),
    join(local, 'adapters/host-node/compile-cache.mjs'));
  await writeFile(join(local, 'index.mjs'), `
export const calls=[];
export function connect(options) {calls.push(options);return Promise.resolve(Object.freeze({selected:options}));}
`);
  const entry: typeof import('../packages/node/index.mjs') =
    await import(pathToFileURL(join(node, 'index.mjs')).href);
  const provider: {calls: FixtureLocalOptions[]} =
    await import(pathToFileURL(join(local, 'index.mjs')).href);
  t.after(() => scratch.passed());
  return {entry, provider};
}

test('ordinary open captures documented options and explicit Mock consent before lazy import', async t => {
  const f = await facade(t);
  const callback = () => 'original';
  let profileReads = 0;
  const input = {stateDir: '.mock-original', get profile() {profileReads++; return 'mock' as const;},
    installation: {resolveSourceSecret: callback}};
  const pending = f.entry.open(input);
  input.stateDir = '.replacement';
  input.installation.resolveSourceSecret = () => 'replacement';
  const client = await pending;
  assert.equal(profileReads, 1);
  assert.equal(client.info.stateDir, resolve('.mock-original'));
  assert.equal(f.provider.calls[0].profile, 'mock');
  assert.strictEqual(f.provider.calls[0].installation.resolveSourceSecret, callback);
});

test('ordinary connect retains explicit selection rather than a later caller mutation', async t => {
  const f = await facade(t);
  const input: {mode: 'local'; profile: 'mock' | 'live'; installation: {directory: string}} =
    {mode: 'local', profile: 'mock', installation: {directory: '.original'}};
  const pending = f.entry.connect(input);
  input.profile = 'live'; input.installation.directory = '.replacement';
  await pending;
  assert.equal(f.provider.calls[0].profile, 'mock');
  assert.equal(f.provider.calls[0].installation.directory, '.original');
});

test('absent profile stays absent and an inherited profile cannot consent to Mock setup', async t => {
  const f = await facade(t);
  await f.entry.connect({mode: 'local'});
  assert.equal(Object.hasOwn(f.provider.calls[0], 'profile'), false);
  await assert.rejects(f.entry.connect(Object.assign(Object.create({profile: 'mock'}),
    {mode: 'local'})), {code: 'InvalidConnectionOptions'});
  assert.equal(f.provider.calls.length, 1);
});

test('public open retains default and explicit Local state-directory behavior', async t => {
  const f = await facade(t);
  const first = await f.entry.open();
  assert.equal(first.info.stateDir, resolve('.actql'));
  const second = await f.entry.open({stateDir: '.actql-explicit', durability: 'durable', consentRefs: ['original']});
  assert.equal(second.info.stateDir, resolve('.actql-explicit'));
  assert.deepEqual(f.provider.calls, [
    {mode: 'local', owner: 'local', installation: {directory: resolve('.actql'), hostCapacityPolicy: undefined}},
    {mode: 'local', owner: 'local', durability: 'durable', consentRefs: ['original'],
      installation: {directory: resolve('.actql-explicit'), hostCapacityPolicy: undefined}},
  ]);
});

test('public open preserves its original closed fields and type refusals before Local dispatch', async t => {
  const f = await facade(t);
  for (const raw of [null, [], {unknown: true}, {stateDir: ''}, {stateDir: 1},
    {profile: false}, {profile: null}, {profile: ''}, {[Symbol('unknown')]: true},
    {installation: null}, {installation: []}, {installation: {directory: '/foreign'}}]) {
    await assert.rejects(f.entry.open(raw as Parameters<typeof f.entry.open>[0]), {code: 'InvalidOpenOptions'});
  }
  assert.equal(f.provider.calls.length, 0);
});

test('Remote validation never invokes Local dispatch', async t => {
  const f = await facade(t);
  await assert.rejects(f.entry.connect({mode: 'remote', endpoint: 'not-an-origin',
    token: 'not-a-secret-fixture'}), {code: 'InvalidConnectionEndpoint'});
  assert.equal(f.provider.calls.length, 0);
});

test('registered SDK startup admits diagnostic and heap options and refuses preloaded modules', async t => {
  const scratch = await createOwnedScratch({parent: join(root, '_build'),
    prefix: 'node-registered-source-maps-', label: 'registered SDK startup flags'});
  const entry = join(scratch.path, 'entry.cjs');
  const resolved = join(scratch.path, 'adapters', 'host-node');
  await mkdir(resolved, {recursive: true});
  await copyFile(join(root, 'packages/local-node/initial-control-public-dispatch.cjs'),
    join(scratch.path, 'initial-control-public-dispatch.cjs'));
  await writeFile(join(resolved, 'initial-control-package-custody.cjs'), `
    module.exports = {prepareOrdinaryModelSdkInstallation(value) {
      if (value !== 'registration') throw new Error('UnexpectedOriginal');
      console.log('custody');
    }};
  `);
  await writeFile(entry, `
    try {
      require('./initial-control-public-dispatch.cjs').prepareOrdinaryModelSdkInstallation('registration');
    } catch (error) { console.log(error.code); process.exitCode = 1; }
  `);
  const preload = join(scratch.path, 'preload.cjs');
  await writeFile(preload, "'use strict';\n");
  const base = {...process.env};
  delete base.NODE_OPTIONS;
  for (const {args, options, result} of [
    {args: [], options: undefined, result: 'custody'},
    {args: ['--enable-source-maps'], options: undefined, result: 'custody'},
    {args: [], options: '--enable-source-maps', result: 'custody'},
    {args: ['--enable-source-maps'], options: '--no-warnings --max-old-space-size=4096', result: 'custody'},
    {args: ['--max-old-space-size=4096'], options: '--max-semi-space-size=64', result: 'custody'},
    {args: ['--require', preload], options: undefined, result: 'InitialControlSdkImageUnavailable'},
    {args: [], options: `--require "${preload}"`, result: 'InitialControlSdkImageUnavailable'},
  ]) {
    const env = options === undefined ? base : {...base, NODE_OPTIONS: options};
    const child = spawnSync(process.execPath, [...args, entry], {encoding: 'utf8', env, timeout: 10000});
    assert.ifError(child.error);
    assert.equal(child.signal, null);
    assert.equal(child.stdout.trim(), result, child.stderr);
    assert.equal(child.status, result === 'custody' ? 0 : 1, child.stderr);
  }
  t.after(() => scratch.passed());
});
