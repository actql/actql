import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {once} from 'node:events';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import test from 'node:test';
import {mkdtemp, mkdir, readFile, readdir, realpath, writeFile, rename, rm, stat, open} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, join, dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {parse} from 'acorn';
import {PRIVATE_EVIDENCE_BINDING_FILE, PRIVATE_EVIDENCE_KEY_FILE} from './local-continuation-evidence.mjs';
import {withOriginalFile} from './source-profile-json.mjs';
import {openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {publishInstalledEffect} from './installed-effect.mjs';
import {publishInstalledSource} from './installed-source.mjs';
import {openStoreOwnerLease} from '../store-local/publication-store-ownership.mjs';
import {localSqliteContentEvidenceStartup, localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {assertStoreOwnerHeld, observeStoreOwnerAcquisitions}
  from '../store-local/fixtures/publication-owner-lock.fixture.mjs';

const authority = 'sha256:' + 'a'.repeat(64);
const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
const openKeyHost = directory => openInstalledRemoteHttpHost({
  directory, authenticate: () => 'owner',
  authorization: {accountConfiguration: JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'cleanup-fixture',
    entries: [{entry_id: 'allow-run', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {all: true}, exclusions: []}],
  })},
});

test('ordinary retained Host reuses the owner-only key and refuses changed originals', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-ordinary-evidence-key-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const keyPath = join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE);
  const bindingPath = join(root, 'checkpoints', 'private-evidence-binding');
  const first = await openKeyHost(root);
  await first.close();
  const key = await readFile(keyPath);
  t.after(() => key.fill(0));
  assert.equal(key.length, 32);
  assert.equal((await stat(keyPath)).mode & 0o777, 0o600);
  const binding = await readFile(bindingPath, 'utf8');
  assert.equal((await stat(bindingPath)).mode & 0o777, 0o600);
  assert.equal(binding[142], 'A');
  assert.equal(binding.slice(71, 142), hash(key));

  const reopened = await openKeyHost(root);
  await reopened.close();
  assert.equal(hash(await readFile(keyPath)), hash(key));
  assert.equal(await readFile(bindingPath, 'utf8'), binding);

  const expectRefusal = code => assert.rejects(openKeyHost(root), {code});
  await rename(keyPath, keyPath + '.original');
  await expectRefusal('PrivateEvidenceKeyUnavailable');
  await assert.rejects(stat(keyPath), {code: 'ENOENT'});
  const replacement = Buffer.alloc(32, 7);
  await writeFile(keyPath, replacement, {mode: 0o600});
  await expectRefusal('PrivateEvidenceKeyGenerationMismatch');
  assert.equal(hash(await readFile(keyPath)), hash(replacement));
  await rename(keyPath + '.original', keyPath);

  await writeFile(bindingPath, binding.slice(0, -1) + (binding.endsWith('a') ? 'b' : 'a'));
  await expectRefusal('PrivateEvidenceKeyUnavailable');
  assert.equal(hash(await readFile(keyPath)), hash(key));
  assert.notEqual(await readFile(bindingPath, 'utf8'), binding);
  await writeFile(bindingPath, binding);
  const restored = await openKeyHost(root);
  await restored.close();
});

const startupChild = fileURLToPath(new URL('./fixtures/ordinary-evidence-startup-child.fixture.mjs', import.meta.url));
const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
const {namespace: pendingNamespace, key: pendingKey, bodyBytes: pendingBytes} =
  localSqliteContentEvidenceStartup;

async function startupRoot(t) {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-evidence-startup-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  return root;
}

function runStartup(root, stop) {
  const run = spawnSync(process.execPath, [startupChild, root, ...(stop === undefined ? [] : [stop])],
    {encoding: 'utf8', timeout: 20_000});
  assert.equal(run.error, undefined, run.stderr);
  return run;
}

function withStartupJournal(root, writable, operation) {
  const journal = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: !writable});
  try {return operation(journal);}
  finally {journal.close();}
}

const readStartupPending = root => withStartupJournal(root, false, journal =>
  journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?')
    .get(pendingNamespace, pendingKey));

function assertStartupRefused(root) {
  const run = runStartup(root);
  assert.equal(run.status, 1, run.stderr);
  assert.equal(run.stdout.trim(), 'PrivateEvidenceKeyUnavailable');
}

for (const stop of ['after-commit', 'after-state-sync', 'after-key-directory-create', 'before-key-ack']) {
  test(`ordinary Host recovers the same evidence installation after a process stops ${stop}`, async t => {
    const root = await startupRoot(t);
    const stopped = runStartup(root, stop);
    assert.equal(stopped.signal, 'SIGKILL', stopped.stderr);
    const pending = readStartupPending(root);
    assert.equal(pending.revision, 0);
    assert.equal(pending.body.byteLength, pendingBytes);
    const databasePath = join(root, stateDirectory, journalDatabaseFile);
    const savedDatabase = await stat(databasePath, {bigint: true});
    const accountOriginals = ['source/account.json', 'state/account.json',
      'state/initialization.json', 'account/account.json'].map(name => join(root, name));
    const originalAccounts = await Promise.all(accountOriginals.map(path => readFile(path)));
    const key = join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE);
    const binding = join(root, 'checkpoints', PRIVATE_EVIDENCE_BINDING_FILE);
    let keyBefore;
    let bindingBefore;
    if (stop === 'before-key-ack') {
      keyBefore = hash(await readFile(key));
      bindingBefore = await readFile(binding);
    } else {
      await assert.rejects(stat(key), {code: 'ENOENT'});
      await assert.rejects(stat(binding), {code: 'ENOENT'});
    }
    const reopened = runStartup(root);
    assert.equal(reopened.status, 0, reopened.stderr);
    assert.equal(reopened.stdout.trim(), 'opened');
    assert.equal(readStartupPending(root), undefined);
    const reopenedDatabase = await stat(databasePath, {bigint: true});
    assert.equal(reopenedDatabase.dev, savedDatabase.dev);
    assert.equal(reopenedDatabase.ino, savedDatabase.ino);
    assert.deepEqual(await Promise.all(accountOriginals.map(path => readFile(path))), originalAccounts);
    const originalKey = await readFile(key);
    try {
      const originalBinding = await readFile(binding);
      if (stop === 'before-key-ack') {
        assert.equal(hash(originalKey), keyBefore);
        assert.deepEqual(originalBinding, bindingBefore);
      }
      const repeated = runStartup(root);
      assert.equal(repeated.status, 0, repeated.stderr);
      assert.equal(hash(await readFile(key)), hash(originalKey));
      assert.deepEqual(await readFile(binding), originalBinding);
    } finally {originalKey.fill(0);}
  });
}

test('ordinary Host refuses a missing key on a completed empty installation, including with a forged pending record', async t => {
  const root = await startupRoot(t);
  const opened = runStartup(root);
  assert.equal(opened.status, 0, opened.stderr);
  assert.equal(readStartupPending(root), undefined);
  const directory = join(root, 'checkpoints');
  for (const name of [PRIVATE_EVIDENCE_KEY_FILE, PRIVATE_EVIDENCE_BINDING_FILE]) {
    await rename(join(directory, name), join(root, name));
  }
  assertStartupRefused(root);
  assert.deepEqual(await readdir(directory), []);
  withStartupJournal(root, true, journal => {
    assert.equal(journal.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_runs'").get().count, 0);
    journal.prepare('INSERT INTO actql_records (namespace, record_key, revision, body) VALUES (?, ?, 0, ?)')
      .run(pendingNamespace, pendingKey, Buffer.alloc(pendingBytes, 0x7a));
  });
  assertStartupRefused(root);
  assert.deepEqual(await readdir(directory), []);
});

test('ordinary Host refuses a pending evidence record from a different adoption', async t => {
  const root = await startupRoot(t);
  const another = await startupRoot(t);
  for (const directory of [root, another]) {
    const stopped = runStartup(directory, 'after-commit');
    assert.equal(stopped.signal, 'SIGKILL', stopped.stderr);
  }
  const own = readStartupPending(root).body;
  const foreign = readStartupPending(another).body;
  assert.notDeepEqual(own, foreign);
  withStartupJournal(root, true, journal => {
    journal.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?')
      .run(foreign, pendingNamespace, pendingKey);
  });
  assertStartupRefused(root);
  await assert.rejects(stat(join(root, 'checkpoints')), {code: 'ENOENT'});
  assert.deepEqual(readStartupPending(root).body, foreign);
});

test('ordinary Host refuses an incomplete evidence key after a process stops with only the original binding published', async t => {
  const root = await startupRoot(t);
  const stopped = runStartup(root, 'before-key-material');
  assert.equal(stopped.signal, 'SIGKILL', stopped.stderr);
  const pending = readStartupPending(root);
  assert.equal(pending.body.byteLength, pendingBytes);
  const directory = join(root, 'checkpoints');
  const binding = join(directory, PRIVATE_EVIDENCE_BINDING_FILE);
  const before = (await readdir(directory)).sort();
  const originalBinding = await readFile(binding);
  await assert.rejects(stat(join(directory, PRIVATE_EVIDENCE_KEY_FILE)), {code: 'ENOENT'});
  assertStartupRefused(root);
  assert.deepEqual((await readdir(directory)).sort(), before);
  assert.deepEqual(await readFile(binding), originalBinding);
  assert.deepEqual(readStartupPending(root), pending);
});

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

test('combined Host retains the original Store while its key file close is pending', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-combined-key-close-'));
  let verified = false;
  t.after(async () => {
    if (verified && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') await rm(root, {recursive: true, force: true});
  });
  const publication = join(root, 'publication');
  const checkpoints = join(root, 'checkpoints');
  const acquired = observeStoreOwnerAcquisitions(t.mock);
  const open = fs.promises.open;
  const refusal = new Error('InjectedOriginalKeyCloseRefusal');
  let handle, originalClose, allowClose = false, opens = 0, writes = 0, closes = 0;
  fs.promises.open = async function (path, flags, ...options) {
    const opened = await Reflect.apply(open, this, [path, flags, ...options]);
    if (flags !== 'wx' || typeof path !== 'string' || dirname(path) !== checkpoints ||
        !basename(path).startsWith('.private-evidence-')) return opened;
    opens++;
    assert.equal(handle, undefined);
    handle = opened;
    originalClose = handle.close;
    const write = handle.writeFile;
    handle.writeFile = function (...args) {writes++; return Reflect.apply(write, this, args);};
    handle.close = async function () {
      closes++;
      if (!allowClose) throw refusal;
      await Reflect.apply(originalClose, this, []);
    };
    return handle;
  };
  syncBuiltinESMExports();

  let failure;
  try {
    await assert.rejects(openKeyHost(root), error => {failure = error; return true;});
    const initial = failure.cleanupHandle?.status();
    t.diagnostic(JSON.stringify({code: failure.code, sameRefusal: failure.primaryFailure === refusal,
      pending: initial?.pending, acquired: acquired.length, opens, writes, closes, root}));
    assert.equal(failure.code, 'InstalledHostInitializationFailed');
    assert.equal(failure.primaryFailure, refusal);
    assert.equal(initial?.pending, true);
    assert.equal(acquired.length, 1);
    assert.equal(acquired[0].isOpen, true);
    assertStoreOwnerHeld(publication);
    assert.equal((await handle.stat()).isFile(), true);
    await assert.rejects(stat(join(checkpoints, 'private-evidence.key')), {code: 'ENOENT'});
    const pendingCloses = closes;
    allowClose = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(acquired[0].isOpen, false);
    assert.equal(openStoreOwnerLease(publication).close(), true);
    assert.deepEqual({opens, writes, closes}, {opens: 1, writes: 1, closes: pendingCloses + 1});
    verified = true;
  } finally {
    fs.promises.open = open;
    syncBuiltinESMExports();
    allowClose = true;
    if (failure?.cleanupHandle?.status().pending) await failure.cleanupHandle.retry();
    if (handle?.fd >= 0) await Reflect.apply(originalClose, handle, []);
  }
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
