import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import test from 'node:test';
import {mkdtemp, mkdir, readFile, readdir, writeFile, rm, stat, open} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {createHash} from 'node:crypto';
import {parse} from 'acorn';
import {PRIVATE_EVIDENCE_KEY_FILE} from './local-continuation-evidence.mjs';
import {withOriginalFile} from './source-profile-json.mjs';
import {publishInstalledEffect} from './installed-effect.mjs';
import {publishInstalledSource} from './installed-source.mjs';

const authority = 'sha256:' + 'a'.repeat(64);
const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');


test('ordinary concurrent first setup across processes admits only one key generation', {timeout: 15000}, async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-concurrent-private-key-'));
  const directory = join(root, 'checkpoints');
  t.after(() => rm(root, {recursive: true, force: true}));
  const moduleUrl = new URL('./local-continuation-evidence.mjs', import.meta.url).href;
  const source = [
    "import fs from 'node:fs';",
    "import {syncBuiltinESMExports} from 'node:module';",
    "import {once} from 'node:events';",
    "const [moduleUrl, directory, authority] = process.argv.slice(1);",
    "const {openNodeEvidenceKey} = await import(moduleUrl);",
    "const lstat = fs.promises.lstat;",
    "fs.promises.lstat = async function(path, ...rest) {",
    "  try {return await Reflect.apply(lstat, this, [path, ...rest]);}",
    "  catch (cause) {",
    "    if (path === directory && cause.code === 'ENOENT') {",
    "      const proceed = once(process, 'message');",
    "      process.send('absent');",
    "      await proceed;",
    "    }",
    "    throw cause;",
    "  }",
    "};",
    "syncBuiltinESMExports();",
    "try {",
    "  const key = await openNodeEvidenceKey(directory, authority, {mode: 'fresh'});",
    "  key.fill(0);",
    "  process.send('created');",
    "} catch (cause) {process.send(cause.code ?? 'uncoded-failure');}",
    "process.disconnect();",
  ].join('\n');
  function contender() {
    const child = spawn(process.execPath, ['--input-type=module', '-e', source, moduleUrl, directory, authority],
      {stdio: ['ignore', 'ignore', 'inherit', 'ipc']});
    t.after(() => {if (child.exitCode === null) child.kill();});
    return {child, absent: once(child, 'message'), finished: once(child, 'exit')};
  }
  const contenders = [contender(), contender()];
  const observations = await Promise.all(contenders.map(({absent}) => absent.then(([message]) => message)));
  assert.deepEqual(observations, ['absent', 'absent']);
  const replies = contenders.map(({child}) => once(child, 'message'));
  for (const {child} of contenders) child.send('initialize');
  const results = (await Promise.all(replies)).map(([message]) => message).sort();
  assert.deepEqual(results, ['PrivateEvidenceInitializationConflict', 'created']);
  assert.deepEqual(await Promise.all(contenders.map(child => child.finished)), [[0, null], [0, null]]);
  assert.deepEqual((await readdir(directory)).sort(), ['private-evidence-binding', PRIVATE_EVIDENCE_KEY_FILE]);
  const key = await readFile(join(directory, PRIVATE_EVIDENCE_KEY_FILE));
  const binding = await readFile(join(directory, 'private-evidence-binding'), 'utf8');
  assert.equal(key.length, 32);
  const store = hash(JSON.stringify(['local', authority]));
  const base = store + hash(key);
  assert.equal(binding, base + 'A' + hash('content-evidence-store:A:' + store + base));
  key.fill(0);
});

test('public publication leaves no Run journal or key after either profile is refused', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-key-publication-root-'));
  const root = join(parent, 'host');
  const profile = join(parent, 'missing-profile.json');
  t.after(() => rm(parent, {recursive: true, force: true}));
  await assert.rejects(publishInstalledSource({directory: root, sourceProfilePath: profile}),
    {code: 'InvalidInstalledSourceProfile'});
  await assert.rejects(publishInstalledEffect({directory: root, effectProfilePath: profile}),
    {code: 'InvalidInstalledEffectProfile'});
  for (const path of ['state', 'requests', 'checkpoints', 'publication/store.json', 'host-format.json']) {
    await assert.rejects(stat(join(root, path)), {code: 'ENOENT'});
  }
});

// Exact existing-owner writer body with an explicit close-fault port around a
// real FileHandle. This is physical FD custody, not a full Host qualification.
const ownerSource = readFileSync(new URL('./local-continuation-evidence.mjs', import.meta.url), 'utf8');
const declaration = parse(ownerSource, {ecmaVersion: 'latest', sourceType: 'module'}).body
  .find(node => node.type === 'FunctionDeclaration' && node.id.name === 'writePrivateEvidenceInitializationFile');
assert(declaration);
function originalWriter(openFile) {
  return new Function('withOriginalFile', 'openFile', 'dirname',
    ownerSource.slice(declaration.start, declaration.end) + ';return writePrivateEvidenceInitializationFile;')
  (withOriginalFile, openFile, dirname);
}

test('ordinary key writer retains the same close and never rewrites after a close refusal', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-key-close-')), path = join(root, 'intent');
  let handle, port, closeCalls = 0, writes = 0, replacementCalls = 0;
  const write = originalWriter(async (name, flags, mode) => {
    assert.equal(name, path); handle = await open(name, flags, mode);
    const close = handle.close;
    return port = {writeFile(bytes) {writes++; return handle.writeFile(bytes);}, sync: () => handle.sync(),
      async close() {assert.strictEqual(this, port); closeCalls++;
        if (closeCalls === 1) return false; await Reflect.apply(close, handle, []);}};
  });
  let original;
  await assert.rejects(write(path, Buffer.from('original-intent'), () => {}), error => {
    original = error; return error.cleanupPending === true;
  });
  assert.equal(original.cleanupHandle.status().pending, true);
  assert.equal((await handle.stat()).isFile(), true);
  // The fixture's original captured function stays in the custody helper;
  // another diagnostic callback cannot settle or replace it.
  port.close = () => {replacementCalls++; throw new Error('ReplacementMustNotRun');};
  await original.cleanupHandle.retry();
  assert.equal(original.cleanupHandle.status().pending, false);
  assert.equal(closeCalls, 2); assert.equal(writes, 1); assert.equal(replacementCalls, 0);
  assert.deepEqual(await readFile(path), Buffer.from('original-intent'));
  await assert.rejects(handle.stat(), {code: 'EBADF'});
});

test('ordinary key partial write keeps its primary failure and close-only original cleanup', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-key-partial-')), path = join(root, 'intent');
  const primary = new Error('OriginalPartialKeyIntentWrite');
  let handle, closeCalls = 0, writes = 0;
  const write = originalWriter(async (name, flags, mode) => {
    handle = await open(name, flags, mode); const close = handle.close;
    return {async writeFile(bytes) {writes++; await handle.writeFile(bytes.subarray(0, 3)); throw primary;},
      sync() {assert.fail('Partial write cannot confirm sync');},
      async close() {closeCalls++; if (closeCalls === 1) return false; await Reflect.apply(close, handle, []);}};
  });
  let held;
  await assert.rejects(write(path, Buffer.from('original-intent'), () => {}), error => {
    held = error; return error.cleanupPending === true && error.cause === primary;
  });
  assert.strictEqual(held.cleanupHandle.primaryFailure, primary);
  assert.equal((await handle.stat()).isFile(), true);
  await held.cleanupHandle.retry();
  assert.equal(held.cleanupHandle.status().pending, false);
  assert.deepEqual(await readFile(path), Buffer.from('ori'));
  assert.equal(writes, 1); assert.equal(closeCalls, 2);
});

test('ordinary key sync failure retains its original FD without repeating sync on cleanup', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-key-sync-')), path = join(root, 'original');
  await writeFile(path, Buffer.from('original-key-intent'), {mode: 0o600});
  const primary = new Error('OriginalKeySyncFailure');
  const syncDeclaration = parse(ownerSource, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(node => node.type === 'FunctionDeclaration' && node.id.name === 'syncPrivateEvidenceInitializationPath');
  let handle, closeCalls = 0, syncCalls = 0;
  const sync = new Function('withOriginalFile', 'openFile', 'dirname',
    ownerSource.slice(syncDeclaration.start, syncDeclaration.end) + ';return syncPrivateEvidenceInitializationPath;')
  (withOriginalFile, async (name, flags) => {
    assert.equal(name, path); handle = await open(name, flags); const close = handle.close;
    return {sync() {syncCalls++; throw primary;},
      async close() {closeCalls++; if (closeCalls === 1) return false; await Reflect.apply(close, handle, []);}};
  }, dirname);
  let held;
  await assert.rejects(sync(path, () => {}), error => {
    held = error; return error.cleanupPending === true && error.cause === primary;
  });
  assert.strictEqual(held.cleanupHandle.primaryFailure, primary);
  await held.cleanupHandle.retry();
  assert.equal(held.cleanupHandle.status().pending, false);
  assert.equal(syncCalls, 1); assert.equal(closeCalls, 2);
  assert.deepEqual(await readFile(path), Buffer.from('original-key-intent'));
});


test('public Effect publication refuses a legacy Store without installing a key', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-publication-no-key-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  await mkdir(join(root, 'publication'));
  await writeFile(join(root, 'host-format.json'), JSON.stringify({
    version: 'actql-local-host-root/0.1', isolation: 'execution-namespace',
  }), {mode: 0o600});
  await writeFile(join(root, 'publication', 'store.json'), 'prior publication Store');
  const files = (await readdir(root, {recursive: true})).sort();
  const contract = await readFile(join(root, 'publication', 'store.json'));
  await assert.rejects(publishInstalledEffect({directory: root, effectProfilePath: 'missing-profile.json'}),
    error => {
      assert.equal(error.code, 'InstalledHostInitializationFailed');
      assert.equal(error.primaryFailure.code, 'LegacyHostRootFormat');
      assert.equal(error.cleanupHandle.status().pending, false);
      return true;
    });
  assert.deepEqual((await readdir(root, {recursive: true})).sort(), files);
  assert.deepEqual(await readFile(join(root, 'publication', 'store.json')), contract);
  await assert.rejects(stat(join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE)), {code: 'ENOENT'});
});
