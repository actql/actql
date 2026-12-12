import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import test from 'node:test';
import {mkdtemp, readFile, readdir, writeFile, rename, rm, lstat, stat, open} from 'node:fs/promises';
import {readFileSync, existsSync} from 'node:fs';
import {tmpdir, userInfo} from 'node:os';
import {join, dirname, resolve} from 'node:path';
import {createHash} from 'node:crypto';
import {parse} from 'acorn';
import {preparePrivateEvidenceKeyInstallation, PRIVATE_EVIDENCE_KEY_FILE}
  from './local-continuation-evidence.mjs';
import {prepareOrdinaryHostJournal, ordinaryHostJournalInstallation} from './ordinary-host-journal.mjs';
import {hasCanonicalHostDatabase} from './canonical-host-root.mjs';
import {withOriginalFile} from './source-profile-json.mjs';
import {createAccountConstruction} from './account-construction.mjs';
import {prepareOrdinaryLocalAccount} from './ordinary-local-account.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../local-node/request-preparation-adapter.mjs';
import {hostResultStorePolicy} from './host-result-service-recipe.cjs';
import {snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy, selectInstalledHostEnvironment} from './installed-host-policy.mjs';
import {originalInitialControlClose, retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {prepareOrdinaryHostResult} from './ordinary-host-result.mjs';
import {publishInstalledEffect, publishInstalledSource} from './embedded-local.mjs';
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';
import {openStoreOwnerLease} from '../store-local/publication-store-ownership.mjs';
import {assertStoreOwnerHeld, observeStoreOwnerAcquisitions}
  from '../store-local/fixtures/publication-owner-lock.fixture.mjs';

const authority = 'sha256:' + 'a'.repeat(64);
const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
async function fixture(root, forwardOwnership = true, storeAuthorityCid = authority) {
  root ??= await mkdtemp(join(tmpdir(), 'actql-ordinary-evidence-key-'));
  const originals = {host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(originals);
  let key, store;
  try {await journal.admitRootFormat(root); await journal.openRequestJournal(join(root, 'requests'), {});}
  catch (cause) {await journal.close(); throw cause;}
  const directory = join(root, 'checkpoints'), storeDirectory = join(root, 'publication');
  const preparedOwnership = forwardOwnership ? journal.publicationOwnership() : undefined;
  return {root, directory, journal, originals, options: {storeDirectory, storeAuthorityCid,
    preparedOwnership, assertCurrent: () => journal.assertInitializationCurrent(),
    rootAdmission: journal.privateEvidenceRootAdmission()},
  async prepare() {
    key = await preparePrivateEvidenceKeyInstallation(directory, this.options); return key;
  }, async adopt({confirm = true} = {}) {
    store = await openLocalPublicationStore({directory: storeDirectory, storeAuthorityCid,
      capacityBytes: 1048576, maxObjectBytes: 65536, maxObjects: 32,
      maxContractNodes: 1000, maxContractDepth: 64, privateEvidenceKey: key?.key},
    createPublicationContractControlFixture(), undefined, undefined, preparedOwnership);
    if (confirm) await key?.adoptStore(store);
  }, async close() {
    await journal.close(); await store?.close();
    assert.equal((await journal.close()).pending, false);
    key?.key.fill(0);
  }};
}

test('ordinary key setup persists real owner-only material and reopens the same adopted Store generation', async () => {
  const first = await fixture(); let saved, generation, binding;
  try {
    const key = await first.prepare();
    saved = await readFile(join(first.directory, PRIVATE_EVIDENCE_KEY_FILE));
    assert.equal(saved.length, 32); assert.deepEqual(key.key, saved);
    assert.equal((await stat(join(first.directory, PRIVATE_EVIDENCE_KEY_FILE))).mode & 0o777, 0o600);
    generation = key.keyId; assert.equal(generation, hash(saved));
    const pending = await readFile(join(first.directory, 'private-evidence-binding'));
    assert.equal(pending.byteLength, 214);
    assert.equal(pending[142], 'P'.charCodeAt(0));
    assert.equal((await stat(join(first.directory, 'private-evidence-binding'))).mode & 0o777, 0o600);
    await assert.rejects(key.adoptStore({storeAuthorityCid: authority}),
      {code: 'InvalidPrivateEvidenceInstallation'});
    await assert.rejects(key.adoptStore({storeAuthorityCid: authority, status: () => ({closed: true})}),
      {code: 'InvalidPrivateEvidenceInstallation'});
    await first.adopt();
    binding = await readFile(join(first.directory, 'private-evidence-binding'));
    assert.deepEqual(binding.subarray(0, 142), pending.subarray(0, 142));
    assert.equal(binding[142], 'A'.charCodeAt(0));
  } finally {await first.close();}
  const reopened = await fixture(first.root);
  try {
    const key = await reopened.prepare(); assert.equal(key.keyId, generation); assert.deepEqual(key.key, saved);
    await reopened.adopt();
    assert.deepEqual(await readFile(join(reopened.directory, 'private-evidence-binding')), binding);
  } finally {saved.fill(0); await reopened.close();}
});

for (const scenario of ['absent marker', 'original marker', 'foreign marker', 'replaced key']) {
  test(`ordinary pending key binding checks the original Store and key after ${scenario}`, async t => {
    const first = await fixture();
    t.after(() => rm(first.root, {recursive: true, force: true}));
    const bindingPath = join(first.directory, 'private-evidence-binding');
    const storePath = join(first.options.storeDirectory, 'store.json');
    let generation, pending;
    try {
      generation = (await first.prepare()).keyId;
      pending = await readFile(bindingPath);
      if (scenario !== 'absent marker') await first.adopt({confirm: false});
    } finally {await first.close();}
    if (scenario === 'foreign marker') {
      const original = JSON.parse(await readFile(storePath, 'utf8'));
      await writeFile(storePath, JSON.stringify({...original, store_authority_cid: 'sha256:' + 'b'.repeat(64)}));
    } else if (scenario === 'replaced key') {
      await writeFile(join(first.directory, PRIVATE_EVIDENCE_KEY_FILE), Buffer.alloc(32, 8));
    }
    const reopened = await fixture(first.root);
    try {
      if (scenario === 'foreign marker' || scenario === 'replaced key') {
        await assert.rejects(reopened.prepare(), {code: scenario === 'foreign marker'
          ? 'PrivateEvidenceAdoptedStateMissing' : 'PrivateEvidenceKeyGenerationMismatch'});
        assert.deepEqual(await readFile(bindingPath), pending);
        return;
      }
      assert.equal((await reopened.prepare()).keyId, generation);
      if (scenario === 'absent marker') {
        await assert.rejects(stat(storePath), {code: 'ENOENT'});
        assert.deepEqual(await readFile(bindingPath), pending);
      } else {
        assert.notDeepEqual(await readFile(bindingPath), pending);
      }
      await reopened.adopt();
      assert.notDeepEqual(await readFile(bindingPath), pending);
    } finally {await reopened.close();}
  });
}

test('ordinary interrupted binding replacement ignores its private staging file on reopen', async t => {
  const first = await fixture();
  t.after(() => rm(first.root, {recursive: true, force: true}));
  const binding = join(first.directory, 'private-evidence-binding');
  let staged, generation, pending;
  const renameOriginal = fs.promises.rename;
  try {
    generation = (await first.prepare()).keyId;
    pending = await readFile(binding);
    fs.promises.rename = async function (source, target) {
      if (target === binding) {
        staged = source;
        throw Object.assign(new Error('InterruptedBindingReplacement'), {code: 'EIO'});
      }
      return Reflect.apply(renameOriginal, this, [source, target]);
    };
    syncBuiltinESMExports();
    await assert.rejects(first.adopt(), {code: 'EIO'});
  } finally {
    fs.promises.rename = renameOriginal;
    syncBuiltinESMExports();
    await first.close();
  }
  assert.deepEqual(await readFile(binding), pending);
  assert.match(staged, /\.private-evidence-adoption-/u);
  const discarded = await readFile(staged);
  assert.equal(discarded[142], 'A'.charCodeAt(0));
  assert.equal((await stat(staged)).mode & 0o777, 0o600);
  const reopened = await fixture(first.root);
  try {
    assert.equal((await reopened.prepare()).keyId, generation);
    assert.deepEqual(await readFile(binding), discarded);
    assert.deepEqual(await readFile(staged), discarded);
  } finally {await reopened.close();}
});

for (const damage of ['lost Store', 'corrupt proof', 'missing proof']) {
  test(`ordinary adopted key binding refuses a ${damage} without rewriting`, async t => {
    const first = await fixture();
    t.after(() => rm(first.root, {recursive: true, force: true}));
    try {await first.prepare(); await first.adopt();} finally {await first.close();}
    const bindingPath = join(first.directory, 'private-evidence-binding');
    let original = await readFile(bindingPath);
    if (damage === 'lost Store') {
      await rename(first.options.storeDirectory, first.options.storeDirectory + '.test-owned-original');
    } else if (damage === 'corrupt proof') {
      original[original.length - 1] ^= 1;
      await writeFile(bindingPath, original);
    } else {
      original = original.subarray(0, 142);
      await writeFile(bindingPath, original);
    }
    const reopened = await fixture(first.root);
    try {
      await assert.rejects(reopened.prepare(), {code: damage === 'lost Store'
        ? 'PrivateEvidenceAdoptedStateMissing' : 'PrivateEvidenceKeyUnavailable'});
      assert.deepEqual(await readFile(bindingPath), original);
    } finally {await reopened.close();}
  });
}

test('ordinary adopted key loss refuses without regenerating from absence or its retained binding', async () => {
  const first = await fixture();
  try {await first.prepare(); await first.adopt();} finally {await first.close();}
  const path = join(first.directory, PRIVATE_EVIDENCE_KEY_FILE);
  await rename(path, path + '.test-owned-original');
  const reopened = await fixture(first.root);
  try {
    await assert.rejects(reopened.prepare(), {code: 'PrivateEvidenceKeyUnavailable'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    assert.equal((await stat(path + '.test-owned-original')).size, 32);
  } finally {await reopened.close();}
});

test('ordinary lost Store and key directories cannot become another first key initialization', async () => {
  const first = await fixture();
  try {await first.prepare(); await first.adopt();} finally {await first.close();}
  const publication = join(first.root, 'publication');
  await rename(publication, publication + '.test-owned-original');
  await rename(first.directory, first.directory + '.test-owned-original');
  const reopened = await fixture(first.root);
  try {
    assert.equal(await reopened.prepare(), undefined);
    await assert.rejects(stat(reopened.directory), {code: 'ENOENT'});
    assert.equal((await stat(join(first.directory + '.test-owned-original', PRIVATE_EVIDENCE_KEY_FILE))).size, 32);
    assert.equal((await stat(join(publication + '.test-owned-original', 'store.json'))).isFile(), true);
  } finally {await reopened.close();}
});

const privateEvidenceFiles = ['private-evidence-binding', PRIVATE_EVIDENCE_KEY_FILE];
for (const [interruption, retained] of [
  ['missing key', [privateEvidenceFiles[0]]],
  ['missing binding', [privateEvidenceFiles[1]]],
  ['empty directory', []],
]) {
  test(`ordinary interrupted key setup refuses ${interruption} with a reinstall message`, async () => {
    const first = await fixture();
    try {await first.prepare();} finally {await first.close();}
    const fingerprints = [];
    for (const name of privateEvidenceFiles) {
      const path = join(first.directory, name);
      if (retained.includes(name)) {
        const bytes = await readFile(path);
        fingerprints.push([path, hash(bytes)]);
        bytes.fill(0);
      } else {
        await rename(path, join(first.root, `${name}.test-owned-original`));
      }
    }
    const reopened = await fixture(first.root);
    try {
      await assert.rejects(reopened.prepare(), {code: 'PrivateEvidenceKeyUnavailable', message: /reinstall the Local Host/iu});
      assert.deepEqual(await readdir(first.directory), retained);
      for (const [path, expected] of fingerprints) {
        const bytes = await readFile(path);
        assert.equal(hash(bytes), expected);
        bytes.fill(0);
      }
    } finally {await reopened.close();}
  });
}

test('ordinary adopted key corruption refuses the changed generation without overwriting it', async () => {
  const first = await fixture();
  try {await first.prepare(); await first.adopt();} finally {await first.close();}
  const path = join(first.directory, PRIVATE_EVIDENCE_KEY_FILE), wrong = Buffer.alloc(32, 7);
  await rename(path, path + '.test-owned-original'); await writeFile(path, wrong, {mode: 0o600});
  const reopened = await fixture(first.root);
  try {
    await assert.rejects(reopened.prepare(), {code: 'PrivateEvidenceKeyGenerationMismatch'});
    assert.deepEqual(await readFile(path), wrong);
  } finally {await reopened.close();}
});

test('ordinary existing no-key Store cannot infer first adoption from missing key metadata', async () => {
  const first = await fixture();
  try {await first.adopt();} finally {await first.close();}
  const reopened = await fixture(first.root);
  try {
    assert.equal(await reopened.prepare(), undefined);
    await assert.rejects(stat(reopened.directory), {code: 'ENOENT'});
    await reopened.adopt();
  } finally {await reopened.close();}
});

test('ordinary no-key Store stays open for Results but refuses Content before preparation', async () => {
  const first = await fixture();
  try {await first.adopt();} finally {await first.close();}
  const reopened = await fixture(first.root, false);
  const control = createPublicationContractControlFixture();
  const view = prepareOrdinaryHostResult(reopened.originals,
    {root: reopened.root, control, storeAuthorityCid: authority}, () => assert.fail('No business Run'));
  try {
    await view.initialize();
    const store = await view.openStore({directory: join(reopened.root, 'publication'), storeAuthorityCid: authority,
      capacityBytes: 1048576, maxObjectBytes: 65536, maxObjects: 32,
      maxContractNodes: 1000, maxContractDepth: 64}, control);
    view.assertCurrent(); assert.equal(store.status().closed, false);
    assert.throws(() => view.assertContentCurrent(), {message: 'InstalledContentEvidenceUnavailable'});
    await assert.rejects(stat(reopened.directory), {code: 'ENOENT'});
  } finally {await reopened.journal.close(); await view.close(); await reopened.close();}
});

test('ordinary key first setup refuses another Owner or directory before key creation', async () => {
  const f = await fixture();
  try {
    await assert.rejects(preparePrivateEvidenceKeyInstallation(f.directory,
      {...f.options, preparedOwnership: {}}), {code: 'PublicationStoreOwnershipLost'});
    await assert.rejects(preparePrivateEvidenceKeyInstallation(join(f.root, 'other'), f.options),
      {code: 'InvalidPrivateEvidenceInstallation'});
    await assert.rejects(stat(f.directory), {code: 'ENOENT'});
  } finally {await f.close();}
});

test('ordinary concurrent setup cannot pass the same Store exclusion or replace its key', async () => {
  const first = await fixture();
  const keyPath = join(first.directory, PRIVATE_EVIDENCE_KEY_FILE);
  const snapshot = async () => {
    const names = (await readdir(first.root, {recursive: true})).sort();
    return Promise.all(['', ...names].map(async name => {
      // Inspect the lock file's metadata without opening it outside SQLite.
      const {dev, ino, mode, size, mtimeNs, ctimeNs} = await lstat(join(first.root, name), {bigint: true});
      return {name, dev, ino, mode, size, mtimeNs, ctimeNs};
    }));
  };
  const assertUnchangedRejection = async () => {
    const before = await snapshot();
    await assert.rejects(fixture(first.root), {code: 'PublicationStoreBusy'});
    assert.deepEqual(await snapshot(), before, 'the refused opener left the Store root unchanged');
  };
  let saved;
  try {
    try {
      await first.prepare();
      saved = await readFile(keyPath);
      await assertUnchangedRejection();
      assert.deepEqual(await readFile(keyPath), saved);
      await first.adopt();
      await assertUnchangedRejection();
      assert.deepEqual(await readFile(keyPath), saved);
    } finally {await first.close();}
    const successor = await fixture(first.root);
    try {
      assert.deepEqual((await successor.prepare()).key, saved);
      assert.deepEqual(await readFile(keyPath), saved);
    } finally {await successor.close();}
  } finally {saved?.fill(0);}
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

test('ordinary public setup reopens the same key before handling Source and Effect profiles', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-key-publication-root-'));
  const root = join(parent, 'host');
  const profile = join(parent, 'missing-profile.json');
  const keyPath = join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE);
  t.after(() => rm(parent, {recursive: true, force: true}));
  await assert.rejects(publishInstalledSource({directory: root, sourceProfilePath: profile}),
    {code: 'InvalidInstalledSourceProfile'});
  const key = await readFile(keyPath);
  try {
    assert.equal(key.length, 32);
    assert.equal((await stat(join(root, 'publication', 'store.json'))).isFile(), true);
    await assert.rejects(stat(join(root, 'requests')), {code: 'ENOENT'});
    await assert.rejects(publishInstalledEffect({directory: root, effectProfilePath: profile}),
      {code: 'InvalidInstalledEffectProfile'});
    assert.deepEqual(await readFile(keyPath), key);
  } finally {
    key.fill(0);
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

test('ordinary Journal retains the same exclusion until a partial key FD closes independently', async t => {
  const acquired = observeStoreOwnerAcquisitions(t.mock);
  const f = await fixture(undefined, false), path = join(f.root, 'partial-key-intent');
  const publication = join(f.root, 'publication');
  let handle, allowClose = false, closeCalls = 0, writes = 0, keyAttempts = 0;
  const writer = originalWriter(async (name, flags, mode) => {
    handle = await open(name, flags, mode); const close = handle.close;
    return {writeFile(bytes) {writes++; return handle.writeFile(bytes);}, sync: () => handle.sync(),
      async close() {closeCalls++; if (!allowClose) return false; await Reflect.apply(close, handle, []);}};
  });
  const resultSource = readFileSync(new URL('./ordinary-host-result.mjs', import.meta.url), 'utf8');
  const resultDeclaration = parse(resultSource, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(node => node.type === 'ExportNamedDeclaration' && node.declaration?.id?.name === 'prepareOrdinaryHostResult').declaration;
  const prepare = new Function('join', 'ordinaryHostJournalInstallation', 'openLocalPublicationStore',
    'preparePrivateEvidenceKeyInstallation', resultSource.slice(resultDeclaration.start, resultDeclaration.end) +
    ';return prepareOrdinaryHostResult;')(join, ordinaryHostJournalInstallation,
    () => assert.fail('Partial key FD precedes Store construction'), async (_directory, options) => {
      keyAttempts++; await writer(path, Buffer.from('original-key-intent'), options.assertCurrent);
      assert.fail('Original close is still pending');
    });
  const control = Object.freeze({}), subject = {root: f.root, storeAuthorityCid: authority, control};
  const view = prepare(f.originals, subject, () => assert.fail('No business Run'));
  let held;
  try {
    await assert.rejects(view.initialize(),
      error => {held = error; return error.code === 'HostResultPublicationCleanupPending';});
    assert.equal(acquired.length, 1);
    const owner = acquired[0];
    assert.equal(owner.isOpen, true);
    assertStoreOwnerHeld(publication);
    const afterJournal = await f.journal.close();
    assert.equal(afterJournal.journalPending, false);
    assert.equal(afterJournal.privateEvidencePending, true);
    assert.equal(afterJournal.pending, true);
    assert.equal(owner.isOpen, true);
    assertStoreOwnerHeld(publication);
    assert.equal(acquired.length, 1);
    assert.equal((await handle.stat()).isFile(), true);
    allowClose = true;
    assert.equal((await held.cleanupHandle.retry()).pending, false);
    assert.equal((await f.journal.close()).pending, false);
    assert.equal(owner.isOpen, false);
    assert.equal(openStoreOwnerLease(publication).close(), true);
    assert.equal(keyAttempts, 1); assert.equal(writes, 1); assert.equal(closeCalls, 2);
  } finally {
    allowClose = true;
    await view.close(); await f.close();
  }
});

test('ordinary Result projects the original Effect key before opening the same Store', async () => {
  const f = await fixture(undefined, false);
  const source = readFileSync(new URL('./embedded-local.mjs', import.meta.url), 'utf8');
  const declarations = parse(source, {ecmaVersion: 'latest', sourceType: 'module'}).body;
  const declaration = declarations.find(node => node.type === 'ExportNamedDeclaration' &&
    node.declaration?.id?.name === 'readHostResultPublicationPreparation').declaration;
  const keySelection = declarations.find(node => node.type === 'FunctionDeclaration' &&
    node.id?.name === 'installedResultEvidenceKey');
  const key = Buffer.alloc(32, 7), mockKey = Buffer.alloc(32, 8);
  const runtime = Object.freeze({}), control = createPublicationContractControlFixture();
  f.originals.installation.projectRuntime = runtime;
  f.originals.installation.effectInstallation = Object.freeze({privateEvidenceKey: key});
  f.originals.installation.mockAccount = {evidenceKey: {key: mockKey}};
  let current = true;
  const read = new Function('readHostJournalPreparation', 'runtimeCore', 'localPublicationStoreAuthorityCid',
    source.slice(keySelection.start, keySelection.end) + '\n' +
    source.slice(declaration.start, declaration.end) + ';return readHostResultPublicationPreparation;')(
    originals => {
      assert.strictEqual(originals, f.originals);
      assert.equal(current, true, 'The original Host still owns the projection');
      return {root: f.root, principalId: 'fixture-owner'};
    }, actual => {assert.strictEqual(actual, runtime); return {publicationControl: control};},
    (root, principal) => {
      assert.equal(root, f.root); assert.equal(principal, 'fixture-owner'); return authority;
    });
  const subject = read(f.originals);
  assert.strictEqual(subject.privateEvidenceKey, key);
  const view = prepareOrdinaryHostResult(f.originals, subject, () => assert.fail('No business Run'));
  try {
    const options = {directory: join(f.root, 'publication'), storeAuthorityCid: authority,
      capacityBytes: 1048576, maxObjectBytes: 65536, maxObjects: 32,
      maxContractNodes: 1000, maxContractDepth: 64, privateEvidenceKey: key};
    assert.throws(() => view.openStore({...options, privateEvidenceKey: Buffer.from(key)}, control),
      {message: 'ForeignInstalledHostPublicationStore'});
    const store = await view.openStore(options, control);
    assert.equal(store.status().closed, false);
    assert.deepEqual(key, Buffer.alloc(32, 7), 'Store setup preserves the supplier-owned key');
    assert.equal(existsSync(join(f.directory, PRIVATE_EVIDENCE_KEY_FILE)), false,
      'An independently supplied key does not generate a replacement');
    delete f.originals.installation.effectInstallation;
    assert.strictEqual(read(f.originals).privateEvidenceKey, mockKey,
      'The existing Mock key remains the fallback original');
    current = false;
    assert.throws(() => read(f.originals), /The original Host still owns the projection/u);
  } finally {
    await f.journal.close();
    assert.equal((await view.close()).pending, false);
    await f.close();
    key.fill(0); mockKey.fill(0);
  }
});

// Execute the actual public caller and private setup declarations. Profile I/O
// and the Core contract control are explicit ports; Root/Store/key filesystem
// initialization and original cleanup below use their production owners.
function publicEffectPublisher(publishProfile, {kind = 'Effect', resultPreparation = prepareOrdinaryHostResult} = {}) {
  const source = readFileSync(new URL('./embedded-local.mjs', import.meta.url), 'utf8');
  const ast = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const declaration = name => ast.body.map(node => node.declaration ?? node)
    .find(node => node.type === 'FunctionDeclaration' && node.id.name === name);
  const names = ['localPublicationStoreAuthorityCid', 'localPublicationStoreOptions',
    'preparePublicationRoot', 'publishInstalled' + kind];
  const declarations = names.map(name => {
    const node = declaration(name);
    assert.ok(node, `Missing publication declaration ${name}`);
    return source.slice(node.start, node.end).replaceAll('import.meta', 'moduleLifetime');
  }).join('\n');
  const control = createPublicationContractControlFixture();
  const runtimeUrl = new URL('../../_build/js/release/build/' +
    'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
  return new Function('resolve', 'join', 'userInfo', 'readFile',
    'runtimeUrl', 'packageRoot', 'snapshotHostCapacityPolicy', 'snapshotHostLookupExecutionPolicy',
    'selectInstalledHostEnvironment', 'publishInstalled' + kind + 'Profile',
    'hasCanonicalHostDatabase', 'prepareOrdinaryHostJournal', 'prepareOrdinaryHostResult', 'runtimeCore',
    'openHostInitializationPreparation', 'closeHostInitializationPreparation',
    'createAccountConstruction', 'prepareOrdinaryLocalAccount',
    'originalInitialControlClose', 'retainInstalledHostInitializationFailure',
    'readHostResultPublicationRunRequirements', 'readHostEffectResultPublicationRunRequirements',
    'hostResultStorePolicy', 'clientOperationError', 'cid', 'moduleLifetime', `
      const localStateRoot=()=>{throw Error('No default Root selected');};
      const assertInstalledConnectorTable=()=>{throw Error('No custom catalogue selected');};
      ${declarations}
return publishInstalled${kind};
    `)(resolve, join, userInfo, readFile, runtimeUrl,
    new URL('../../', import.meta.url).pathname, snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy,
    selectInstalledHostEnvironment, publishProfile,
    hasCanonicalHostDatabase, prepareOrdinaryHostJournal, resultPreparation, () => ({publicationControl: control}),
    openHostInitializationPreparation, closeHostInitializationPreparation,
    createAccountConstruction, prepareOrdinaryLocalAccount,
    originalInitialControlClose, retainInstalledHostInitializationFailure,
    () => {throw Error('Publication setup grants no Pure Run');},
    () => {throw Error('Publication setup grants no Effect Run');},
    hostResultStorePolicy, code => Object.assign(new Error(code), {code}),
    value => hash(JSON.stringify(value)), import.meta);
}

test('public Effect publication initializes its original key and Store before provider publication', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-publication-root-'));
  const keyPath = join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE);
  let calls = 0;
  const publish = publicEffectPublisher(async (_path, options) => {
    assert.equal(options.root, root);
    calls++;
    assert.equal(existsSync(keyPath), true, 'The first publisher must not spend first setup on only the Root marker');
    assert.equal((await stat(keyPath)).size, 32);
    assert.equal((await stat(keyPath)).mode & 0o777, 0o600);
    assert.equal(existsSync(join(root, 'publication', 'store.json')), true);
    assert.equal(existsSync(join(root, 'requests')), false, 'Publication setup does not open a business Journal');
    return {published: true};
  });
  assert.deepEqual(await publish({directory: root, effectProfilePath: 'explicit-fixture-profile'}), {published: true});
  assert.equal(calls, 1);
  const before = await readFile(keyPath);
  const publishedContract = JSON.parse(await readFile(join(root, 'publication', 'store.json')));
  const next = {host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(next);
  let key;
  try {
    assert.equal(await journal.admitRootFormat(root), 'current');
    key = await preparePrivateEvidenceKeyInstallation(join(root, 'checkpoints'), {
      storeDirectory: join(root, 'publication'), storeAuthorityCid: publishedContract.store_authority_cid,
      preparedOwnership: journal.privateEvidenceInitializationOwnership(),
      assertCurrent: () => journal.assertInitializationCurrent(),
      rootAdmission: journal.privateEvidenceRootAdmission(),
    });
    assert.ok(key);
    assert.deepEqual(key.key, before, 'A later Host reopens the same durable original generation');
  } finally {
    key?.key.fill(0); before.fill(0);
    assert.equal((await journal.close()).pending, false);
  }
});


test('public Source then Effect publication keeps the same adopted key without a business Journal', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-publication-source-effect-'));
  const keyPath = join(root, 'checkpoints', PRIVATE_EVIDENCE_KEY_FILE);
  let calls = 0;
  const published = async () => {calls++; return calls;};
  const source = publicEffectPublisher(published, {kind: 'Source'});
  assert.equal(await source({directory: root, sourceProfilePath: 'source-fixture'}), 1);
  const key = await readFile(keyPath);
  try {
    const effect = publicEffectPublisher(published);
    assert.equal(await effect({directory: root, effectProfilePath: 'effect-fixture'}), 2);
    assert.deepEqual(await readFile(keyPath), key);
    assert.equal(existsSync(join(root, 'requests')), false);
  } finally {key.fill(0);}
});

test('public publication preserves existing no-key Store refusal without inferring a new key', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-publication-no-key-'));
  const storeAuthorityCid = hash(JSON.stringify({version: 'actql-local-store-owner/0.1',
    root, principalId: userInfo().username}));
  const first = await fixture(root, true, storeAuthorityCid);
  try {await first.adopt();} finally {await first.close();}
  const publish = publicEffectPublisher(async () => 'published');
  assert.equal(await publish({directory: first.root, effectProfilePath: 'effect-fixture'}), 'published');
  assert.equal(existsSync(join(first.directory, PRIVATE_EVIDENCE_KEY_FILE)), false);
});

test('public publication retains original Store cleanup and cannot publish before its close ACK', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-publication-close-'));
  let closeCalls = 0, published = 0, original;
  const publish = publicEffectPublisher(async () => {published++;}, {
    resultPreparation(...args) {
      original = prepareOrdinaryHostResult(...args);
      const close = original.close;
      return {initialize: () => original.initialize(), openStore: (...values) => original.openStore(...values),
        async close() {
          closeCalls++;
          if (closeCalls <= 2) return {pending: true};
          return Reflect.apply(close, original, []);
        }};
    },
  });
  let failure;
  await assert.rejects(publish({directory: root, effectProfilePath: 'effect-fixture'}), cause => {
    failure = cause;
    return cause.cleanupPending === true && cause.cleanupHandle.status().pending === true;
  });
  assert.equal(published, 0);
  assert.equal(closeCalls, 2);
  const other = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  try {await assert.rejects(other.admitRootFormat(root), {code: 'PublicationStoreBusy'});}
  finally {assert.equal((await other.close()).pending, false);}
  await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.equal(closeCalls, 3);
  assert.equal(published, 0, 'Cleanup never retries provider publication');
  assert.throws(() => original.assertCurrent(), {code: 'HostResultPublicationUnavailable'});
});
