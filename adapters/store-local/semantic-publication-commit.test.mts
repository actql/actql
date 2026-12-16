import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readdir, readFile, rm, type FileHandle} from 'node:fs/promises';
import fsPromises from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join, sep} from 'node:path';
import type {Stats, PathLike} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {createHash, type BinaryLike} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {DatabaseSync, type SQLInputValue, type StatementResultingChanges, type StatementSync} from 'node:sqlite';
import {
  interceptContentDirectorySync,
  interceptPublicationDirectorySync,
  openCombinedWorkspaceContent,
} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type Store = Awaited<ReturnType<typeof openCombinedWorkspaceContent>>;
type PendingPublication = Error & {
  cleanupPending?: boolean;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<{pending: boolean}>};
};
const recovery = fileURLToPath(new URL('./semantic-publication-recovery.fixture.mjs', import.meta.url));
const control = createPublicationContractControlFixture();
const cid = (text: BinaryLike) => `sha256:${createHash('sha256').update(text).digest('hex')}`;
const contract = control.seal('run_invocation', JSON.stringify({
  version: 'actql-run-invocation/0.1', invocation_template_cid: cid('template'),
  observation_set_cid: cid('observations'),
}));
const configuration = (directory: string) => ({directory,
  capacityBytes: 1048576, maxObjectBytes: 65536, maxObjects: 100,
  maxContractNodes: 4096, maxContractDepth: 64});
const aliasPath = (directory: string, identity: string) => join(directory, 'publication', 'contracts', identity.slice(7) + '.json');
const objectPath = (directory: string, wire: string) => join(directory, 'publication', 'objects', cid(wire).slice(7));

function physicalObjects(directory: string) {
  const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try { return Number(database.prepare('SELECT count(*) AS objects FROM physical_objects').get()!.objects); }
  finally { database.close(); }
}

async function retainContentHolding(store: Store, label: string, bytes: Buffer) {
  const bodyCid = cid(bytes);
  const writer = store.createPreparedObjectWriter(bytes.length);
  await writer.append(bytes);
  const {prepared} = await writer.seal(bodyCid);
  const record = {
    version: 'actql-local-physical-holding/0.1',
    namespace: 'content',
    holding_cid: cid(`holding ${label}`),
    manifest_cid: cid(`manifest ${label}`),
    objects: [{cid: bodyCid, byte_count: bytes.length}],
  };
  await store.commitPhysicalHolding(record, [prepared]);
  return record;
}

test('current Store reopens without walking immutable holdings and reads only the selected original', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-holding-selection-'));
  const holdings = join(directory, 'publication', 'physical-holdings');
  const objects = join(directory, 'publication', 'objects');
  const selectedConfiguration = configuration(directory);
  const body = Buffer.from('history 7');
  let store: Store | undefined;
  let passed = false;
  t.after(async () => {
    await store?.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original holding history retained at ${directory}`);
  });
  store = await openCombinedWorkspaceContent(selectedConfiguration);
  const records = [];
  const retainedObjects = [];
  for (let index = 0; index < 12; index++) {
    const bytes = Buffer.from(`history ${index}`);
    const path = join(objects, cid(bytes).slice(7));
    records.push(await retainContentHolding(store, String(index), bytes));
    retainedObjects.push({path, bytes, state: await fsPromises.lstat(path)});
  }
  const retainedCapacity = store.status();
  assert.equal(await store.close(), true);
  store = undefined;

  const acknowledgements: string[] = [];
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
    acknowledgements.push(path);
    await sync();
  });
  const originals = {readdir: fsPromises.readdir, lstat: fsPromises.lstat, open: fsPromises.open};
  const enumerations: string[] = [], stats: string[] = [], reads: string[] = [], payloadStats: string[] = [];
  t.mock.method(fsPromises, 'readdir', (path: PathLike, ...args: unknown[]) => {
    if (String(path) === holdings) enumerations.push(String(path));
    return Reflect.apply(originals.readdir, fsPromises, [path, ...args]);
  });
  t.mock.method(fsPromises, 'lstat', (path: PathLike, ...args: unknown[]) => {
    if (String(path).startsWith(holdings + sep)) stats.push(String(path));
    if (String(path).startsWith(objects + sep)) payloadStats.push(String(path));
    return Reflect.apply(originals.lstat, fsPromises, [path, ...args]);
  });
  t.mock.method(fsPromises, 'open', (path: PathLike, ...args: unknown[]) => {
    if (String(path).startsWith(holdings + sep)) reads.push(String(path));
    return Reflect.apply(originals.open, fsPromises, [path, ...args]);
  });
  syncBuiltinESMExports();
  try {
    store = await openCombinedWorkspaceContent(selectedConfiguration);
    assert.deepEqual({enumerations, stats, reads, payloadStats}, {enumerations: [], stats: [], reads: [], payloadStats: []});
    assert.deepEqual(store.status(), retainedCapacity);
    assert.equal(store.publicationCapacitySupports({requiredBytes: selectedConfiguration.capacityBytes,
      objectCount: 0, maxObjectBytes: selectedConfiguration.maxObjectBytes}), false);
    assert.deepEqual(payloadStats, []);
    const selected = records[7]!;
    const selectedPath = join(holdings, selected.holding_cid.slice(7) + '.json');
    assert.deepEqual(await store.inspectPhysicalHolding(selected.holding_cid), selected);
    assert.deepEqual(enumerations, []);
    assert.deepEqual(reads, [selectedPath]);
    assert.ok(stats.length > 0 && stats.every(path => path === selectedPath));
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(selected.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
    assert.deepEqual(Buffer.concat(chunks), body);
    assert.equal(store.status().objectCount, 12);
    assert.deepEqual(acknowledgements, [], 'unchanged publication directories need no acknowledgement');
  } finally {
    t.mock.restoreAll();
    syncBuiltinESMExports();
  }
  assert.equal(await store.close(), true);
  for (const original of retainedObjects) {
    const current = await fsPromises.lstat(original.path);
    assert.deepEqual([current.dev, current.ino], [original.state.dev, original.state.ino]);
    assert.deepEqual(await readFile(original.path), original.bytes);
  }
  passed = true;
});

test('current Store refuses only the selected invalid holding and preserves its bytes or inode', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-invalid-holding-selection-'));
  const holdings = join(directory, 'publication', 'physical-holdings');
  const body = Buffer.from('selected original rows');
  let store: Store | undefined;
  let passed = false;
  t.after(async () => {
    await store?.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original holding records retained at ${directory}`);
  });
  store = await openCombinedWorkspaceContent(configuration(directory));
  const selected = await retainContentHolding(store, 'selected', body);
  assert.equal(await store.close(), true);
  store = undefined;
  const namedPath = (holdingCid: string) => join(holdings, holdingCid.slice(7) + '.json');
  const invalid = [
    {key: cid('malformed'), bytes: Buffer.from('{incomplete'), code: 'InvalidPublicationPhysicalHoldingStore'},
    {key: cid('foreign identity'), bytes: Buffer.from(JSON.stringify(selected)), code: 'InvalidPublicationPhysicalHoldingStore'},
    {key: cid('directory'), bytes: undefined, code: 'InvalidPublicationStoreObject'},
    {key: cid('symlink'), bytes: undefined, code: 'ELOOP'},
  ];
  const paths = invalid.map(item => namedPath(item.key));
  await fsPromises.writeFile(paths[0]!, invalid[0]!.bytes!);
  await fsPromises.writeFile(paths[1]!, invalid[1]!.bytes!);
  await fsPromises.mkdir(paths[2]!);
  await fsPromises.symlink(namedPath(selected.holding_cid), paths[3]!);
  const originals = await Promise.all(paths.map(path => fsPromises.lstat(path)));
  store = await openCombinedWorkspaceContent(configuration(directory));
  assert.deepEqual(await store.inspectPhysicalHolding(selected.holding_cid), selected);
  const chunks: Buffer[] = [];
  await store.consumePhysicalHolding(selected.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
  assert.deepEqual(Buffer.concat(chunks), body);
  for (const [index, item] of invalid.entries()) {
    const path = paths[index]!;
    const original = originals[index]!;
    await assert.rejects(store.inspectPhysicalHolding(item.key), {code: item.code});
    const retained = await fsPromises.lstat(path);
    assert.deepEqual([retained.dev, retained.ino, retained.mode], [original.dev, original.ino, original.mode]);
    if (item.bytes !== undefined) assert.deepEqual(await readFile(path), item.bytes);
  }
  assert.deepEqual(await store.inspectPhysicalHolding(selected.holding_cid), selected);
  assert.equal(store.status().objectCount, 1);
  assert.equal(store.status().storedBytes, body.length);
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store startup refuses a deletion marker for a different holding', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-foreign-holding-deletion-'));
  let store: Store | undefined;
  let passed = false;
  t.after(async () => {
    await store?.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original teardown evidence retained at ${directory}`);
  });

  const body = Buffer.from('original retained payload');
  store = await openCombinedWorkspaceContent(configuration(directory));
  const selected = await retainContentHolding(store, 'retained', body);
  assert.equal(await store.close(), true);
  store = undefined;
  const publication = join(directory, 'publication');
  const marker = join(publication, 'physical-holding-deletions', cid('other holding').slice(7) + '.json');
  const bytes = Buffer.from(JSON.stringify(selected));
  await fsPromises.writeFile(marker, bytes);
  const original = await fsPromises.lstat(marker);
  const payload = objectPath(directory, body.toString('utf8'));
  const payloadBefore = await fsPromises.lstat(payload);

  await assert.rejects(async () => {
    store = await openCombinedWorkspaceContent(configuration(directory));
  }, {code: 'InvalidPublicationPhysicalHoldingStore'});
  assert.deepEqual(await readFile(marker), bytes);
  const saved = await fsPromises.lstat(marker);
  assert.deepEqual([saved.dev, saved.ino], [original.dev, original.ino]);
  assert.deepEqual(await readFile(payload), body);
  const payloadAfter = await fsPromises.lstat(payload);
  assert.deepEqual([payloadAfter.dev, payloadAfter.ino], [payloadBefore.dev, payloadBefore.ino]);

  // Move only the injected marker away to verify that the rejected open returned its owner.
  await fsPromises.rename(marker, join(directory, 'foreign-marker.json'));
  store = await openCombinedWorkspaceContent(configuration(directory));
  assert.deepEqual(await store.inspectPhysicalHolding(selected.holding_cid), selected);
  assert.equal(store.status().objectCount, 1);
  assert.equal(store.status().storedBytes, body.length);
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store resumes the original holding deletion after a failed startup acknowledgement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-reopen-pending-holding-deletion-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false, refuse = true;
  t.after(async () => {
    refuse = false;
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original deletion evidence retained at ${directory}`);
  });
  const payload = 'pending selected deletion';
  const siblingPayload = 'unrelated retained bytes';
  const original = await retainContentHolding(store, 'pending deletion', Buffer.from(payload));
  const sibling = await retainContentHolding(store, 'sibling', Buffer.from(siblingPayload));
  const siblingPath = objectPath(directory, siblingPayload);
  const siblingBefore = await fsPromises.lstat(siblingPath);
  const before = store.status();
  assert.equal(await store.close(), true);

  const deletions = join(directory, 'publication', 'physical-holding-deletions');
  const marker = join(deletions, original.holding_cid.slice(7) + '.json');
  await fsPromises.writeFile(marker, JSON.stringify(original));
  let acknowledgements = 0;
  const failure = Object.assign(new Error('original holding deletion acknowledgement unavailable'), {code: 'EIO'});
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
    if (path === deletions) {
      acknowledgements++;
      if (refuse) throw failure;
    }
    await sync();
  });
  store = await openCombinedWorkspaceContent(selected);
  assert.ok(acknowledgements > 0);
  assert.equal(await store.inspectPhysicalHolding(original.holding_cid), undefined);
  const pending = await store.retirePhysicalHolding(original.holding_cid);
  assert.equal(pending.deleted, false);
  assert.equal(pending.cleanup?.status().pending, true);
  assert.strictEqual((await store.retirePhysicalHolding(original.holding_cid)).cleanup, pending.cleanup);
  assert.deepEqual(store.status(), before);
  assert.deepEqual(await readFile(objectPath(directory, payload)), Buffer.from(payload));
  assert.deepEqual(await store.inspectPhysicalHolding(sibling.holding_cid), sibling);
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});

  refuse = false;
  const refused = acknowledgements;
  assert.equal((await pending.cleanup!.retry()).pending, false);
  assert.ok(acknowledgements > refused);
  assert.deepEqual(await readdir(deletions), []);
  await assert.rejects(readFile(objectPath(directory, payload)), {code: 'ENOENT'});
  assert.deepEqual(store.status(), {closed: false, storedBytes: Buffer.byteLength(siblingPayload), objectCount: 1});
  const siblingAfter = await fsPromises.lstat(siblingPath);
  assert.deepEqual([siblingAfter.dev, siblingAfter.ino], [siblingBefore.dev, siblingBefore.ino]);
  assert.deepEqual(await readFile(siblingPath), Buffer.from(siblingPayload));
  assert.equal(await store.close(), true);
  passed = true;
});

for (const [damage, code] of [
  ['missing', 'PublicationObjectMissing'],
  ['corrupt', 'PublicationObjectCorrupt'],
] as const) {
  test(`current Store refuses a ${damage} payload without disabling a different holding`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-damaged-holding-payload-'));
    let store: Store | undefined;
    let passed = false;
    t.after(async () => {
      await store?.close();
      if (passed) await rm(directory, {recursive: true});
      else t.diagnostic(`Original payload and holding evidence retained at ${directory}`);
    });
    store = await openCombinedWorkspaceContent(configuration(directory));
    const healthy = await retainContentHolding(store, 'healthy', Buffer.from('healthy input'));
    const damaged = await retainContentHolding(store, 'damaged', Buffer.from('damaged input'));
    assert.equal(await store.close(), true);
    store = undefined;
    const payload = objectPath(directory, 'damaged input');
    if (damage === 'missing') await fsPromises.unlink(payload);
    else await fsPromises.writeFile(payload, 'Damaged input');
    const held = join(directory, 'publication', 'physical-holdings', damaged.holding_cid.slice(7) + '.json');
    const retained = await readFile(held);
    const original = await fsPromises.lstat(held);
    store = await openCombinedWorkspaceContent(configuration(directory));
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(healthy.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
    assert.deepEqual(Buffer.concat(chunks), Buffer.from('healthy input'));
    await assert.rejects(store.inspectPhysicalHolding(damaged.holding_cid), {code});
    await assert.rejects(store.consumePhysicalHolding(damaged.holding_cid, 0,
      () => assert.fail('Refused payload must not reach the consumer')), {code});
    assert.deepEqual(await readFile(held), retained);
    const saved = await fsPromises.lstat(held);
    assert.deepEqual([saved.dev, saved.ino], [original.dev, original.ino]);
    assert.equal(await store.close(), true);
    passed = true;
  });
}

test('current Store retires equal-byte holdings only after their own active readers leave', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-interleaved-holding-readers-'));
  const store = await openCombinedWorkspaceContent(configuration(directory));
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original reader and holding evidence retained at ${directory}`);
  });
  const shared = Buffer.from('shared');
  const first = await retainContentHolding(store, 'first', shared);
  const second = await retainContentHolding(store, 'second', shared);
  const unrelated = await retainContentHolding(store, 'unrelated', Buffer.from('different'));
  assert.equal(first.objects[0]!.cid, second.objects[0]!.cid);
  const path = objectPath(directory, 'shared');
  const original = await fsPromises.lstat(path);

  async function consume(holdingCid: string, accept = async () => {}) {
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(holdingCid, 0, async chunk => {
      chunks.push(Buffer.from(chunk));
      await accept();
    });
    return Buffer.concat(chunks);
  }
  function blockReader(holdingCid: string) {
    const entered = Promise.withResolvers<void>();
    const release = Promise.withResolvers<void>();
    const result = consume(holdingCid, async () => {
      entered.resolve();
      await release.promise;
    });
    const started = Promise.race([entered.promise, result.then(() => {
      assert.fail('The original reader finished without entering its consumer');
    })]);
    return {started, result, release: release.resolve};
  }
  const readingFirst = blockReader(first.holding_cid);
  const readingSecond = blockReader(second.holding_cid);
  try {
    await Promise.all([readingFirst.started, readingSecond.started]);
    const retiringFirst = await store.retirePhysicalHolding(first.holding_cid);
    assert.equal(retiringFirst.deleted, false);
    assert.equal(retiringFirst.cleanup!.status().pending, true);
    assert.equal(await store.inspectPhysicalHolding(first.holding_cid), undefined);
    const fourth = await retainContentHolding(store, 'fourth', shared);
    assert.deepEqual((await store.commitPhysicalHolding(fourth, [])).record, fourth);
    assert.equal((await store.retirePhysicalHolding(unrelated.holding_cid)).deleted, true);
    assert.equal(store.status().storedBytes, shared.length);
    assert.equal(store.status().objectCount, 1);
    assert.deepEqual(await consume(fourth.holding_cid), shared);

    readingFirst.release();
    assert.deepEqual(await readingFirst.result, shared);
    assert.equal((await retiringFirst.cleanup!.retry()).pending, false);
    const retiringSecond = await store.retirePhysicalHolding(second.holding_cid);
    assert.equal(retiringSecond.deleted, false);
    assert.equal(retiringSecond.cleanup!.status().pending, true);
    assert.equal(await store.inspectPhysicalHolding(second.holding_cid), undefined);
    assert.deepEqual(await consume(fourth.holding_cid), shared);
    assert.equal(store.status().storedBytes, shared.length);
    const retained = await fsPromises.lstat(path);
    assert.deepEqual([retained.dev, retained.ino], [original.dev, original.ino]);

    readingSecond.release();
    assert.deepEqual(await readingSecond.result, shared);
    assert.equal((await retiringSecond.cleanup!.retry()).pending, false);
    assert.deepEqual(await consume(fourth.holding_cid), shared);
    assert.equal((await store.retirePhysicalHolding(fourth.holding_cid)).deleted, true);
    assert.equal(store.status().storedBytes, 0);
    assert.equal(store.status().objectCount, 0);
    assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), []);
    passed = true;
  } finally {
    readingFirst.release();
    readingSecond.release();
    await Promise.allSettled([readingFirst.result, readingSecond.result]);
  }
});

for (const interruption of ['failed ACK', 'replacement during ACK']) {
  test(`current Store keeps absent prior-lifetime capacity through ${interruption}`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-absent-prior-holding-'));
    let store: Store | undefined;
    let passed = false;
    t.after(async () => {
      await store?.close();
      if (passed) await rm(directory, {recursive: true});
      else t.diagnostic(`Original retirement evidence retained at ${directory}`);
    });
    const selected = configuration(directory);
    store = await openCombinedWorkspaceContent(selected);
    const missing = await retainContentHolding(store, 'absent', Buffer.from('missing'));
    const target = objectPath(directory, 'missing');
    assert.equal(await store.close(), true);
    store = undefined;
    await fsPromises.unlink(target);

    store = await openCombinedWorkspaceContent(selected);
    await assert.rejects(store.inspectPhysicalHolding(missing.holding_cid), {code: 'PublicationObjectMissing'});
    const healthy = Buffer.from('current healthy object');
    const sibling = await retainContentHolding(store, 'healthy', healthy);
    const siblingPath = objectPath(directory, healthy.toString('utf8'));
    const siblingOriginal = await fsPromises.lstat(siblingPath);
    const before = store.status();
    assert.deepEqual(before, {closed: false, storedBytes: healthy.length + 7, objectCount: 2});

    const objects = join(directory, 'publication', 'objects');
    const failure = Object.assign(new Error('Original directory ACK refused'), {code: 'EIO'});
    let attempts = 0;
    interceptPublicationDirectorySync(t, directory, async (path, sync) => {
      if (path === objects && ++attempts === 1) {
        if (interruption === 'failed ACK') throw failure;
        await fsPromises.writeFile(target, 'foreign replacement');
      }
      await sync();
    });
    const retirement = await store.retirePhysicalHolding(missing.holding_cid);
    assert.equal(retirement.deleted, false);
    assert.equal(retirement.cleanup!.status().pending, true);
    assert.equal(attempts, 1);
    assert.deepEqual(store.status(), before);
    assert.deepEqual(await store.inspectPhysicalHolding(sibling.holding_cid), sibling);
    const error = retirement.cleanup!.status().errors.at(-1);
    if (interruption === 'failed ACK') {
      assert.equal(error, failure);
    } else {
      assert.equal((error as NodeJS.ErrnoException).code, 'PublicationObjectAccountingMismatch');
      assert.equal(await readFile(target, 'utf8'), 'foreign replacement');
      await fsPromises.unlink(target);
    }
    assert.equal((await retirement.cleanup!.retry()).pending, false);
    assert.equal(attempts, 2);
    assert.deepEqual(store.status(), {closed: false, storedBytes: healthy.length, objectCount: 1});
    assert.equal((await retirement.cleanup!.retry()).pending, false);
    assert.equal(attempts, 2);
    assert.equal(await store.close(), true);
    store = undefined;
    assert.deepEqual(await readFile(siblingPath), healthy);
    const retained = await fsPromises.lstat(siblingPath);
    assert.deepEqual([retained.dev, retained.ino], [siblingOriginal.dev, siblingOriginal.ino]);
    passed = true;
  });
}

test('current Store keeps an absent live allocation charged until its original inode returns', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-absent-current-holding-'));
  const store = await openCombinedWorkspaceContent(configuration(directory));
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original allocation evidence retained at ${directory}`);
  });
  const holding = await retainContentHolding(store, 'current', Buffer.from('current'));
  const path = objectPath(directory, 'current');
  const original = await fsPromises.lstat(path);
  const detached = join(directory, 'original-allocation');
  await fsPromises.rename(path, detached);
  const before = store.status();
  const retirement = await store.retirePhysicalHolding(holding.holding_cid);
  assert.equal(retirement.deleted, false);
  assert.equal(retirement.cleanup!.status().pending, true);
  assert.equal((retirement.cleanup!.status().errors.at(-1) as NodeJS.ErrnoException).code,
    'PublicationObjectAccountingMismatch');
  assert.deepEqual(store.status(), before);
  await fsPromises.rename(detached, path);
  const restored = await fsPromises.lstat(path);
  assert.deepEqual([restored.dev, restored.ino], [original.dev, original.ino]);
  assert.equal((await retirement.cleanup!.retry()).pending, false);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  await assert.rejects(readFile(path), {code: 'ENOENT'});
  passed = true;
});

test('current Store verifies bounded content against its original digest after reopen', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-bounded-content-writer-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original bounded writer evidence retained at ${directory}`);
  });
  const writer = store.createPreparedObjectWriter(6);
  await writer.append('abc');
  await writer.append(Buffer.from('def'));
  await assert.rejects(writer.append('g'), {code: 'PublicationObjectLimit'});
  const digest = cid('abcdef');
  const stored = await writer.seal(digest);
  assert.equal(stored.cid, digest);
  assert.equal(stored.bytes, 6);
  assert.equal(stored.created, true);
  const record = {version: 'actql-local-physical-holding/0.1', namespace: 'content',
    holding_cid: cid('bounded writer holding'), manifest_cid: cid('bounded writer manifest'),
    objects: [{cid: digest, byte_count: 6}]};
  await store.commitPhysicalHolding(record, [stored.prepared]);
  assert.equal(writer.status().reservationHeld, false);
  assert.equal(stored.prepared.status().pending, false);

  async function read() {
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(record.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
    const content = Buffer.concat(chunks);
    assert.equal(content.toString('utf8'), 'abcdef');
    assert.equal(cid(content), digest);
  }
  await read();
  assert.equal(await store.close(), true);
  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await store.inspectPhysicalHolding(record.holding_cid), record);
  await read();
  assert.deepEqual(store.status(), {closed: false, storedBytes: 6, objectCount: 1});
  assert.equal(await store.close(), true);

  const path = objectPath(directory, 'abcdef');
  const changed = Buffer.from('abcdeg');
  await fsPromises.writeFile(path, changed);
  store = await openCombinedWorkspaceContent(selected);
  await assert.rejects(store.consumePhysicalHolding(record.holding_cid, 0,
    () => assert.fail('changed content reached the consumer')), {code: 'PublicationObjectCorrupt'});
  assert.deepEqual(await readFile(path), changed);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 6, objectCount: 1});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store checks the byte bound before copying and snapshots accepted writer input', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-bounded-writer-input-'));
  const store = await openCombinedWorkspaceContent({...configuration(directory), capacityBytes: 16, maxObjectBytes: 16});
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original writer input evidence retained at ${directory}`);
  });
  const writer = store.createPreparedObjectWriter(16);
  const oversized = Buffer.alloc(2 * 1024 * 1024, 7);
  const originalFrom = Buffer.from;
  let copied = false;
  Buffer.from = function(value: unknown, ...arguments_: unknown[]) {
    if (value === oversized) copied = true;
    return Reflect.apply(originalFrom, Buffer, [value, ...arguments_]);
  };
  try {
    await assert.rejects(writer.append(oversized), {code: 'PublicationObjectLimit'});
  } finally {
    Buffer.from = originalFrom;
  }
  assert.equal(copied, false);
  assert.equal(writer.status().bytes, 0);
  assert.equal(writer.status().reservationHeld, true);
  assert.equal(await writer.cancel(), true);
  const snapshot = store.createPreparedObjectWriter(3);
  const mutable = Uint8Array.of(97, 98, 99);
  const appended = snapshot.append(mutable);
  mutable.fill(120);
  await appended;
  const stored = await snapshot.seal(cid('abc'));
  assert.equal(stored.cid, cid('abc'));
  assert.equal(stored.bytes, 3);
  assert.equal(stored.created, true);
  assert.equal(await stored.prepared.release(), true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store reserves concurrent writer capacity and returns each reservation once', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-shared-writer-capacity-'));
  const store = await openCombinedWorkspaceContent({...configuration(directory),
    capacityBytes: 10, maxObjectBytes: 1024, maxObjects: 3});
  let passed = false;
  const writers: ReturnType<Store['createPreparedObjectWriter']>[] = [];
  const objects = join(directory, 'publication', 'objects');
  t.after(async () => {
    if (!store.status().closed) {
      for (const writer of writers) await writer.cancel();
      await store.close();
    }
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original writer reservations retained at ${directory}`);
  });
  const first = store.createPreparedObjectWriter(6);
  const second = store.createPreparedObjectWriter(4);
  writers.push(first, second);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 10, objectCount: 2});
  assert.deepEqual(await readdir(objects), []);
  assert.equal(first.status().reservationHeld, true);
  assert.equal(second.status().reservationHeld, true);
  assert.throws(() => store.createPreparedObjectWriter(1), {code: 'PublicationStoreCapacity'});
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  await Promise.all([first.append('aaaaaa'), second.append('bbbb')]);

  async function retain(writer: typeof first, value: string) {
    const contentCid = cid(value);
    const stored = await writer.seal(contentCid);
    assert.deepEqual({cid: stored.cid, bytes: stored.bytes, created: stored.created},
      {cid: contentCid, bytes: value.length, created: true});
    await store.commitPhysicalHolding({
      version: 'actql-local-physical-holding/0.1', namespace: 'content',
      holding_cid: cid(`writer holding ${value}`), manifest_cid: cid(`writer manifest ${value}`),
      objects: [{cid: contentCid, byte_count: stored.bytes}],
    }, [stored.prepared]);
    assert.equal(writer.status().reservationHeld, false);
    assert.equal(stored.prepared.status().pending, false);
  }

  await retain(first, 'aaaaaa');
  assert.equal(await first.cancel(), false);
  assert.equal(second.status().reservationHeld, true);
  assert.deepEqual(await readdir(objects), [cid('aaaaaa').slice(7)]);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 10, objectCount: 2});
  assert.throws(() => store.createPreparedObjectWriter(1), {code: 'PublicationStoreCapacity'});

  assert.equal(await second.cancel(), true);
  assert.equal(await second.cancel(), false);
  assert.equal(second.status().reservationHeld, false);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 6, objectCount: 1});
  const third = store.createPreparedObjectWriter(4);
  writers.push(third);
  await third.append('cccc');
  await retain(third, 'cccc');
  assert.deepEqual(store.status(), {closed: false, storedBytes: 10, objectCount: 2});
  assert.deepEqual((await readdir(objects)).sort(), [cid('aaaaaa').slice(7), cid('cccc').slice(7)].sort());
  assert.equal(await store.close(), true);
  passed = true;
});

test('one live combined Store owns directory capacity until it closes', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-exclusive-store-capacity-'));
  const selected = {...configuration(directory), capacityBytes: 1024, maxObjectBytes: 1024};
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original Store capacity retained at ${directory}`);
  });
  const bytes = Buffer.alloc(600);
  const original = await retainContentHolding(store, 'owner-bound capacity', bytes);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 600, objectCount: 1});
  await assert.rejects(async () => {
    const other = await openCombinedWorkspaceContent(selected);
    await other.close();
  }, {code: 'PublicationStoreBusy'});
  assert.deepEqual(await store.inspectPhysicalHolding(original.holding_cid), original);
  assert.equal(await store.close(), true);
  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 600, objectCount: 1});
  assert.throws(() => store.createPreparedObjectWriter(600), {code: 'PublicationStoreCapacity'});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store acknowledges new, duplicate and retired payload names at their own boundaries', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-payload-directory-acks-'));
  const store = await openCombinedWorkspaceContent(configuration(directory));
  const staging = join(directory, 'publication', 'staging');
  const objects = join(directory, 'publication', 'objects');
  const bytes = Buffer.from('one durable allocation with two temporary aliases');
  const objectCid = cid(bytes);
  const path = join(objects, objectCid.slice(7));
  const prepared: Awaited<ReturnType<ReturnType<Store['createPreparedObjectWriter']>['seal']>>[] = [];
  let passed = false;
  t.after(async () => {
    for (const original of prepared) {
      if (original.prepared.status().pending) await original.prepared.release();
    }
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original payload-directory evidence retained at ${directory}`);
  });

  let selectedTemporary: string | undefined;
  const acknowledgments: string[] = [];
  interceptPublicationDirectorySync(t, directory, async (current, sync) => {
    if (current === objects ||
        (current === staging && selectedTemporary !== undefined &&
          !(await readdir(staging)).includes(selectedTemporary))) acknowledgments.push(current);
    await sync();
  });

  async function seal(created: boolean) {
    const writer = store.createPreparedObjectWriter(bytes.length);
    await writer.append(bytes);
    const names = await readdir(staging);
    assert.equal(names.length, 1);
    selectedTemporary = names[0]!;
    acknowledgments.length = 0;
    const stored = await writer.seal(objectCid);
    prepared.push(stored);
    assert.equal(stored.created, created);
    assert.equal(stored.cid, objectCid);
    assert.equal(stored.bytes, bytes.length);
    assert.equal(writer.status().reservationHeld, false);
    assert.deepEqual(await readdir(staging), []);
    selectedTemporary = undefined;
    assert.deepEqual(store.status(), {closed: false, storedBytes: bytes.length, objectCount: 1});
    return stored.prepared;
  }

  const first = await seal(true);
  assert.deepEqual(acknowledgments, [objects]);
  assert.deepEqual(await readFile(path), bytes);
  const original = await fsPromises.lstat(path);

  const duplicate = await seal(false);
  assert.equal(acknowledgments.filter(current => current === staging).length, 1);
  const joined = await fsPromises.lstat(path);
  assert.deepEqual([joined.dev, joined.ino], [original.dev, original.ino]);

  acknowledgments.length = 0;
  assert.equal(await first.release(), true);
  assert.equal(first.status().pending, false);
  assert.equal(duplicate.status().pending, true);
  assert.deepEqual(acknowledgments, []);
  assert.deepEqual(await readFile(path), bytes);
  assert.deepEqual(store.status(), {closed: false, storedBytes: bytes.length, objectCount: 1});
  assert.equal(await duplicate.release(), true);
  assert.equal(duplicate.status().pending, false);
  assert.deepEqual(acknowledgments, [objects]);
  await assert.rejects(readFile(path), {code: 'ENOENT'});
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store recovers a reappeared staging alias without recharging its held inode', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-staging-alias-reopen-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original staged alias retained at ${directory}`);
  });

  const bytes = Buffer.from('same physical object after alias recovery');
  const record = await retainContentHolding(store, 'staging alias', bytes);
  const path = join(directory, 'publication', 'objects', cid(bytes).slice(7));
  const staging = join(directory, 'publication', 'staging');
  const original = await fsPromises.lstat(path);
  // Only reproduce the reappeared directory entry. Its payload and allocation
  // already belong to the same durable holding.
  const alias = join(staging, 'object-00000000-0000-0000-0000-000000000001');
  await fsPromises.link(path, alias);
  const linked = await fsPromises.lstat(alias);
  assert.deepEqual([linked.dev, linked.ino], [original.dev, original.ino]);
  assert.equal((await fsPromises.lstat(path)).nlink, 2);
  assert.equal(await store.close(), true);

  let stagingAcknowledgements = 0;
  interceptPublicationDirectorySync(t, directory, async (current, sync) => {
    if (current === staging) {
      await assert.rejects(fsPromises.lstat(alias), {code: 'ENOENT'});
      stagingAcknowledgements++;
    }
    await sync();
  });
  store = await openCombinedWorkspaceContent(selected);
  assert.equal(stagingAcknowledgements, 1);
  assert.deepEqual(await readdir(staging), []);
  assert.deepEqual(await store.inspectPhysicalHolding(record.holding_cid), record);
  const chunks: Buffer[] = [];
  await store.consumePhysicalHolding(record.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
  assert.deepEqual(Buffer.concat(chunks), bytes);
  const recovered = await fsPromises.lstat(path);
  assert.deepEqual([recovered.dev, recovered.ino, recovered.nlink], [original.dev, original.ino, 1]);
  assert.deepEqual(store.status(), {closed: false, storedBytes: bytes.length, objectCount: 1});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store refuses startup when staging cleanup loses its directory acknowledgement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-staging-ack-reopen-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original staging acknowledgement evidence retained at ${directory}`);
  });
  const staging = join(directory, 'publication', 'staging');
  const temporary = join(staging, 'object-00000000-0000-0000-0000-000000000001');
  assert.equal(await store.close(), true);
  await fsPromises.writeFile(temporary, 'interrupted private preparation');

  let acknowledgements = 0;
  const failure = Object.assign(new Error('lost staging directory acknowledgement'), {code: 'EIO'});
  interceptPublicationDirectorySync(t, directory, async (current, sync) => {
    await sync();
    if (current === staging) {
      await assert.rejects(fsPromises.lstat(temporary), {code: 'ENOENT'});
      acknowledgements++;
      throw failure;
    }
  });
  await assert.rejects(async () => { store = await openCombinedWorkspaceContent(selected); },
    error => error === failure);
  assert.equal(acknowledgements, 1);

  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await readdir(staging), []);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(acknowledgements, 1);
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store recovers the exact chunked Content bytes in another process', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-content-cold-holding-'));
  const selected = configuration(directory);
  let store: Store | undefined;
  let passed = false;
  t.after(async () => {
    await store?.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original chunked Content retained at ${directory}`);
  });
  const expected = '{"id":2}\n{"id":1}\n';
  const expectedCid = 'sha256:982974408fc3063d258439d976049c7f4863d98bedfe933132af17b3636ffd60';
  store = await openCombinedWorkspaceContent(selected);
  const writer = store.createPreparedObjectWriter(18);
  for (const fragment of ['{"id":', '2}\n', '{"id":1}', '\n']) await writer.append(fragment);
  const prepared = await writer.seal(expectedCid);
  assert.equal(prepared.bytes, 18);
  assert.equal(prepared.cid, expectedCid);
  const record = {
    version: 'actql-local-physical-holding/0.1',
    namespace: 'content',
    holding_cid: cid('Content holding fixture'),
    manifest_cid: cid('Content Ref candidate fixture'),
    objects: [{cid: expectedCid, byte_count: prepared.bytes}],
  };
  assert.deepEqual((await store.commitPhysicalHolding(record, [prepared.prepared])).record, record);
  assert.equal(prepared.prepared.status().pending, false);
  assert.equal(await store.close(), true);
  store = undefined;

  const fixture = new URL('../host-node/fixtures/workspace-combined-content-store.fixture.mjs', import.meta.url);
  const child = spawnSync(process.execPath, ['--input-type=module', '--eval', `
    import {openCombinedWorkspaceContent} from ${JSON.stringify(fixture.href)};
    const store = await openCombinedWorkspaceContent(${JSON.stringify(selected)});
    try {
      const holding = await store.inspectPhysicalHolding(${JSON.stringify(record.holding_cid)});
      const chunks = [];
      await store.consumePhysicalHolding(holding.holding_cid, 0, chunk => chunks.push(Buffer.from(chunk)));
      process.stdout.write(JSON.stringify({pid: process.pid, holding, bytes: Buffer.concat(chunks).toString('utf8')}));
    } finally {
      await store.close();
    }
  `], {encoding: 'utf8', timeout: 15_000});
  assert.ifError(child.error);
  assert.equal(child.signal, null);
  assert.equal(child.status, 0, child.stderr);
  const result = JSON.parse(child.stdout);
  assert.notEqual(result.pid, process.pid);
  assert.deepEqual(result.holding, record);
  assert.equal(result.bytes, expected);
  assert.equal(cid(result.bytes), expectedCid);

  store = await openCombinedWorkspaceContent(selected);
  assert.equal((await store.retirePhysicalHolding(record.holding_cid)).deleted, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

async function prepareTransferObject(store: Store, value: string) {
  const bytes = Buffer.from(value, 'utf8');
  const writer = store.createPreparedObjectWriter(bytes.byteLength);
  await writer.append(bytes);
  return writer.seal(cid(bytes));
}

function transferHolding(identifier: string, manifestCid: string,
    objects: readonly Readonly<{cid: string; bytes: number}>[]) {
  return {version: 'actql-local-physical-holding/0.1', namespace: 'remote-transfer',
    holding_cid: cid(identifier), manifest_cid: manifestCid,
    objects: objects.map(object => ({cid: object.cid, byte_count: object.bytes}))};
}

test('current Store recovers a physical Transfer holding and retires its exact objects', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-transfer-holding-reopen-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original Transfer holding retained at ${directory}`);
  });
  const values = ['alpha', '日本語'];
  const prepared = [];
  for (const value of values) prepared.push(await prepareTransferObject(store, value));
  const record = transferHolding('transfer holding a', cid('physical manifest a'), prepared);
  assert.equal((await store.commitPhysicalHolding(record, prepared.map(object => object.prepared))).created, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 14, objectCount: 2});
  assert.equal(prepared.every(object => object.prepared.status().pending === false), true);

  assert.equal(await store.close(), true);
  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await store.inspectPhysicalHolding(record.holding_cid), record);
  const received = [];
  for (let index = 0; index < values.length; index++) {
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(record.holding_cid, index, chunk => { chunks.push(Buffer.from(chunk)); });
    received.push(Buffer.concat(chunks).toString('utf8'));
  }
  assert.deepEqual(received, values);
  const retired = await store.retirePhysicalHolding(record.holding_cid);
  assert.equal(retired.deleted, true);
  assert.equal(retired.cleanup?.status().pending, false);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store charges shared Transfer bytes once and releases each holding independently', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-transfer-holding-shared-'));
  const store = await openCombinedWorkspaceContent(configuration(directory));
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original shared Transfer holdings retained at ${directory}`);
  });
  const manifest = cid('physical manifest shared');
  const first = await prepareTransferObject(store, 'shared');
  const firstRecord = transferHolding('transfer holding first', manifest, [first]);
  await store.commitPhysicalHolding(firstRecord, [first.prepared]);
  const second = await prepareTransferObject(store, 'shared');
  const secondRecord = transferHolding('transfer holding second', manifest, [second]);
  await store.commitPhysicalHolding(secondRecord, [second.prepared]);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 6, objectCount: 1});

  assert.equal((await store.retirePhysicalHolding(firstRecord.holding_cid)).deleted, true);
  assert.equal(store.status().storedBytes, 6);
  const chunks: Buffer[] = [];
  await store.consumePhysicalHolding(secondRecord.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
  assert.equal(Buffer.concat(chunks).toString('utf8'), 'shared');
  assert.equal((await store.retirePhysicalHolding(secondRecord.holding_cid)).deleted, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store retains the exact private evidence and its original confirmation', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-private-evidence-'));
  const selected = configuration(directory);
  const suppliedKey = Buffer.alloc(32, 7);
  let store = await openCombinedWorkspaceContent(selected, {privateEvidence: suppliedKey});
  let refuseConfirmation = false, refusals = 0, passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original private evidence retained at ${directory}`);
  });
  interceptContentDirectorySync(t, directory, 'physical-holdings', async sync => {
    if (refuseConfirmation) {
      refuseConfirmation = false;
      refusals++;
      throw Object.assign(new Error('private holding acknowledgement failed'), {code: 'EIO'});
    }
    await sync();
  });

  suppliedKey.fill(0);
  const name = 'effect_preview', semanticCid = cid('private Effect Preview');
  const holdingCid = cid('private Effect Preview holding');
  const wire = JSON.stringify({value: 'private-preview-marker'});
  const prepared = await store.preparePrivateEvidence(name, wire, semanticCid);
  assert.equal(prepared.prepared.status().pending, true);
  const sealed = await readFile(join(directory, 'publication', 'objects', prepared.physicalCid.slice(7)));
  assert.equal(sealed.byteLength, prepared.bytes);
  assert.equal(cid(sealed), prepared.physicalCid);
  assert.equal(sealed.includes(Buffer.from('private-preview-marker')), false);
  await assert.rejects(readFile(aliasPath(directory, semanticCid)), {code: 'ENOENT'});
  await assert.rejects(store.readPrivateEvidence(name, semanticCid, holdingCid),
    {code: 'PublicationPrivateEvidenceUnavailable'});

  const record = {version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
    holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: prepared.physicalCid, byte_count: prepared.bytes}]};
  await store.commitPhysicalHolding(record, [prepared.prepared]);
  assert.equal(prepared.prepared.status().pending, false);
  assert.deepEqual(await store.readPrivateEvidence(name, semanticCid, holdingCid), Buffer.from(wire));
  await assert.rejects(store.readPrivateEvidence(name, cid('different Preview'), holdingCid),
    {code: 'PublicationPrivateEvidenceUnavailable'});
  await assert.rejects(store.readPrivateEvidence('review_projection', semanticCid, holdingCid),
    {code: 'PublicationPrivateEvidenceCorrupt'});
  assert.equal(await store.close(), true);

  store = await openCombinedWorkspaceContent(selected, {privateEvidence: Buffer.alloc(32, 7)});
  assert.deepEqual(await store.readPrivateEvidence(name, semanticCid, holdingCid), Buffer.from(wire));
  const binding = {name, semanticCid, holdingCid, wire};
  await assert.rejects(store.confirmPrivateEvidence({...binding, wire: '{"value":"different"}'}),
    {code: 'PublicationPrivateEvidenceConflict'});
  refuseConfirmation = true;
  await assert.rejects(store.confirmPrivateEvidence(binding), {code: 'EIO'});
  assert.equal(refusals, 1);
  assert.deepEqual(await store.confirmPrivateEvidence(binding), record);
  assert.deepEqual(await store.inspectPhysicalHolding(holdingCid), record);
  assert.equal(await store.close(), true);

  store = await openCombinedWorkspaceContent(selected, {privateEvidence: Buffer.alloc(32, 8)});
  await assert.rejects(store.readPrivateEvidence(name, semanticCid, holdingCid),
    {code: 'PublicationPrivateEvidenceCorrupt'});
  assert.equal(await store.close(), true);

  store = await openCombinedWorkspaceContent(selected);
  await assert.rejects(store.readPrivateEvidence(name, semanticCid, holdingCid),
    {code: 'PublicationPrivateEvidenceKeyUnavailable'});
  assert.equal((await store.retirePhysicalHolding(holdingCid)).deleted, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store releases uncommitted private evidence on its original prepared owner', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-uncommitted-private-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected, {privateEvidence: true});
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original uncommitted private evidence retained at ${directory}`);
  });
  const semanticCid = cid('uncommitted private Preview'), holdingCid = cid('uncommitted private holding');
  const prepared = await store.preparePrivateEvidence('effect_preview', '{"value":"private"}', semanticCid);
  assert.equal(prepared.prepared.status().pending, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: prepared.bytes, objectCount: 1});
  await assert.rejects(store.readPrivateEvidence('effect_preview', semanticCid, holdingCid),
    {code: 'PublicationPrivateEvidenceUnavailable'});
  await prepared.prepared.release();
  assert.equal(prepared.prepared.status().pending, false);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});

  assert.equal(await store.close(), true);
  store = await openCombinedWorkspaceContent(selected, {privateEvidence: true});
  assert.equal(await store.inspectPhysicalHolding(holdingCid), undefined);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store retains an exact sealed Transfer without preparing its objects again', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-transfer-holding-retained-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original retained Transfer holdings at ${directory}`);
  });
  const values = ['alpha', '日本語'];
  const prepared = [];
  for (const value of values) prepared.push(await prepareTransferObject(store, value));
  const manifest = cid('physical manifest retained');
  const original = transferHolding('original sealed Transfer', manifest, prepared);
  const retained = transferHolding('retained sealed Transfer', manifest, prepared);
  await store.commitPhysicalHolding(original, prepared.map(object => object.prepared));
  const usage = {closed: false, storedBytes: 14, objectCount: 2};
  assert.deepEqual(store.status(), usage);

  assert.deepEqual(await store.commitPhysicalHolding(retained, [], [original.holding_cid]),
    {record: retained, created: true});
  assert.deepEqual(store.status(), usage);
  assert.equal((await store.retirePhysicalHolding(original.holding_cid)).deleted, true);
  assert.equal(await store.inspectPhysicalHolding(original.holding_cid), undefined);
  assert.deepEqual(store.status(), usage);
  assert.equal(await store.close(), true);

  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await store.inspectPhysicalHolding(retained.holding_cid), retained);
  const actual = [];
  for (const index of retained.objects.keys()) {
    const frames: Buffer[] = [];
    await store.consumePhysicalHolding(retained.holding_cid, index, frame => { frames.push(Buffer.from(frame)); });
    actual.push(Buffer.concat(frames).toString('utf8'));
  }
  assert.deepEqual(actual, values);
  assert.equal((await store.retirePhysicalHolding(retained.holding_cid)).deleted, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store borrows physical bytes only from an exact live holding', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-borrowed-content-holding-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original borrowed holding retained at ${directory}`);
  });
  const shared = await prepareTransferObject(store, 'shared rows');
  const unique = await prepareTransferObject(store, 'private output');
  const source = transferHolding('source custody', cid('source manifest'), [shared]);
  const capture = {...transferHolding('content custody', cid('content manifest'), [shared, unique]),
    namespace: 'content'};
  await store.commitPhysicalHolding(source, [shared.prepared]);
  assert.equal(shared.prepared.status().pending, false);
  await assert.rejects(store.commitPhysicalHolding(capture, [shared.prepared, unique.prepared]),
    {code: 'InvalidPublicationPhysicalHoldingOwner'});
  assert.equal(await store.inspectPhysicalHolding(capture.holding_cid), undefined);
  assert.equal(unique.prepared.status().pending, true);
  await store.commitPhysicalHolding(capture, [shared.prepared, unique.prepared], [source.holding_cid]);
  assert.equal(unique.prepared.status().pending, false);

  assert.equal((await store.retirePhysicalHolding(source.holding_cid)).deleted, true);
  const retained = {closed: false, storedBytes: shared.bytes + unique.bytes, objectCount: 2};
  assert.deepEqual(store.status(), retained);
  const foreign = {...capture, holding_cid: cid('foreign custody'), manifest_cid: cid('foreign manifest'),
    objects: source.objects};
  await assert.rejects(store.commitPhysicalHolding(foreign, [], [source.holding_cid]),
    {code: 'PublicationPhysicalHoldingUnavailable'});
  assert.equal(await store.inspectPhysicalHolding(foreign.holding_cid), undefined);
  assert.deepEqual(store.status(), retained);

  assert.equal(await store.close(), true);
  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await store.inspectPhysicalHolding(capture.holding_cid), capture);
  const recovered: string[] = [];
  for (const index of capture.objects.keys()) {
    const chunks: Buffer[] = [];
    await store.consumePhysicalHolding(capture.holding_cid, index, chunk => { chunks.push(Buffer.from(chunk)); });
    recovered.push(Buffer.concat(chunks).toString('utf8'));
  }
  assert.deepEqual(recovered, ['shared rows', 'private output']);
  assert.equal((await store.retirePhysicalHolding(capture.holding_cid)).deleted, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(await store.close(), true);
  passed = true;
});

test('current Store reopens a holding without acknowledging a new borrowed owner', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-borrowed-holding-ack-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false, refuse = false;
  t.after(async () => {
    refuse = false;
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original borrowing evidence retained at ${directory}`);
  });
  const payload = 'one retained object';
  const original = await retainContentHolding(store, 'original', Buffer.from(payload));
  const object = objectPath(directory, payload);
  const before = await fsPromises.lstat(object);
  const usage = store.status();
  assert.equal(await store.close(), true);

  const holdings = join(directory, 'publication', 'physical-holdings');
  const failure = Object.assign(new Error('borrowed holding acknowledgement unavailable'), {code: 'EIO'});
  let acknowledgements = 0;
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
    if (path === holdings) {
      acknowledgements++;
      if (refuse) throw failure;
    }
    await sync();
  });
  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await store.inspectPhysicalHolding(original.holding_cid), original);
  assert.equal(acknowledgements, 0);

  const borrowed = {...original, holding_cid: cid('new borrowed owner')};
  refuse = true;
  await assert.rejects(store.commitPhysicalHolding(borrowed, [], [original.holding_cid]), {code: 'EIO'});
  assert.equal(acknowledgements, 1);
  assert.equal(await store.inspectPhysicalHolding(borrowed.holding_cid), undefined);
  assert.deepEqual(store.status(), usage);

  refuse = false;
  const committed = await store.commitPhysicalHolding(borrowed, [], [original.holding_cid]);
  assert.deepEqual(committed, {record: borrowed, created: true});
  assert.ok(acknowledgements > 1);
  assert.deepEqual(await store.inspectPhysicalHolding(original.holding_cid), original);
  assert.deepEqual(await store.inspectPhysicalHolding(borrowed.holding_cid), borrowed);
  const after = await fsPromises.lstat(object);
  assert.deepEqual([after.dev, after.ino], [before.dev, before.ino]);
  assert.deepEqual(await readFile(object), Buffer.from(payload));
  assert.deepEqual(store.status(), usage);
  assert.equal(await store.close(), true);
  passed = true;
});

test('semantic metadata shares one acknowledged dirty and sealed quota lifetime across durable preparations', async t => {
  const directory=await mkdtemp(join(tmpdir(),'actql-semantic-quota-lifetime-'));
  let store: Store | undefined, header: string | undefined;
  let armed=false;
  let inspectingInventory = false;
  const inventoryWrites: string[] = [];
  const writesInventory = /\b(?:INSERT(?:\s+OR\s+\w+)?\s+INTO|DELETE\s+FROM|UPDATE)\s+physical_objects\b/iu;
  const acknowledgedHeaders: string[]=[];
  t.after(async()=>{armed=false;await store?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if (inspectingInventory && writesInventory.test(sql)) inventoryWrites.push(sql);
    const result=exec.call(this,sql);
    if(armed){
      if(sql==='BEGIN IMMEDIATE'||sql==='ROLLBACK')header=undefined;
      if(sql==='PRAGMA user_version=1'||sql==='PRAGMA user_version=0'){
        assert.equal(this.isTransaction,true,'the quota header belongs to the original native transaction');
        header=sql;
      }
      if(sql==='COMMIT'){
        assert.equal(this.isTransaction,false);
        if(header!==undefined)acknowledgedHeaders.push(header);
        header=undefined;
      }
    }
    return result;
  });
  store=await openCombinedWorkspaceContent(configuration(directory));
  armed=true;
  const originals: Array<typeof contract> = [];
  for(let i=0;i<3;i++){
    const value=control.seal('run_invocation',JSON.stringify({version:'actql-run-invocation/0.1',
      invocation_template_cid:cid('template-'+i),observation_set_cid:cid('observations-'+i)}));
    const previous = originals.at(-1);
    if (previous !== undefined) {
      const before = store.status();
      await assert.rejects(store.putSemantic(value.wire, previous.identity),
        {code: 'PublicationSemanticIdentityConflict'});
      assert.deepEqual(store.status(), before);
      assert.deepEqual(await readFile(aliasPath(directory, previous.identity)), Buffer.from(previous.wire));
    }
    const published = await store.putSemantic(value.wire, value.identity);
    assert.equal(published.semanticCid, value.identity);
    assert.deepEqual(await readFile(aliasPath(directory, value.identity)), Buffer.from(value.wire));
    originals.push(value);
  }
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1'],
    'durable semantic preparation/settlement transactions are separate from the one quota dirty mark');
  assert.equal(store.status().objectCount,3);
  await store.close();
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1','PRAGMA user_version=0'],
    'one real atomic quota seal follows all original physical ACKs at close');
  armed=false;
  const database=new DatabaseSync(join(directory,'state','client.sqlite3'),{readOnly:true});
  try{
    assert.equal(database.prepare('PRAGMA user_version').get()?.user_version,0);
    assert.equal(database.prepare('SELECT objects FROM physical_object_usage').get()?.objects,3);
    assert.equal(database.prepare('SELECT count(*) AS n FROM physical_objects').get()?.n,3);
  }finally{database.close();}
  const inventoryReads: string[] = [];
  const prepare = DatabaseSync.prototype.prepare;
  const prepareHook = t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (/\bFROM\s+physical_objects\b/iu.test(sql) && !/\bWHERE\s+cid\s*=\s*\?/iu.test(sql)) {
      for (const method of ['all', 'get', 'iterate'] as const) {
        const read = statement[method];
        t.mock.method(statement, method, function(this: StatementSync, ...args: SQLInputValue[]) {
          inventoryReads.push(sql);
          return Reflect.apply(read, this, args);
        });
      }
    }
    if (writesInventory.test(sql)) {
      const run = statement.run;
      t.mock.method(statement, 'run', function(this: StatementSync, ...args: SQLInputValue[]) {
        inventoryWrites.push(sql);
        return Reflect.apply(run, this, args);
      });
    }
    return statement;
  });
  try {
    armed = true;
    inspectingInventory = true;
    for (let reopen = 0; reopen < 2; reopen++) {
      store = await openCombinedWorkspaceContent(configuration(directory));
      for (const value of originals) {
        assert.deepEqual(await readFile(aliasPath(directory, value.identity)), Buffer.from(value.wire));
        assert.deepEqual(await readFile(objectPath(directory, value.wire)), Buffer.from(value.wire));
      }
      assert.equal(store.status().objectCount, 3);
      await store.close();
    }
  } finally {
    inspectingInventory = false;
    prepareHook.mock.restore();
  }
  assert.deepEqual(inventoryReads, [], 'a clean open never reads the physical inventory');
  assert.deepEqual(inventoryWrites, [], 'a clean open never rewrites the physical inventory');
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1','PRAGMA user_version=0'],
    'read-only opening, selected reads and close do not dirty or seal physical quota');
});

test('only an actually unsealed physical quota lifetime audits its bounded objects on reopen', async t => {
  const directory=await mkdtemp(join(tmpdir(),'actql-semantic-quota-unclean-'));
  let store: Store | undefined;
  t.after(async()=>{await store?.close();await rm(directory,{recursive:true});});
  const selected={...configuration(directory),maxObjects:3};
  const child=spawnSync(process.execPath,[recovery,JSON.stringify({cut:'unsealed-quota',selection:selected})],
    {encoding:'utf8',timeout:10000,maxBuffer:65536});
  assert.equal(child.status,0,child.stderr);const original=JSON.parse(child.stdout);
  const database=new DatabaseSync(join(directory,'state','client.sqlite3'),{readOnly:true});
  try{
    assert.equal(database.prepare('PRAGMA user_version').get()?.user_version,1);
    assert.equal(database.prepare('SELECT objects FROM physical_object_usage').get()?.objects,0,
      'the unsealed derived snapshot is not a fresh quota grant');
  }finally{database.close();}
  await assert.rejects(openCombinedWorkspaceContent({...selected,maxObjects:2}),{code:'PublicationStoreObjectLimit'});
  const originalLstat=fsPromises.lstat;let observed=0;
  fsPromises.lstat=(async function(this: typeof fsPromises, ...args: Parameters<typeof fsPromises.lstat>){
    const [path] = args;
    if(String(path).startsWith(join(directory,'publication','objects')+sep))observed++;
    return Reflect.apply(originalLstat,this,args);
  }) as typeof fsPromises.lstat;
  syncBuiltinESMExports();
  try{
    store=await openCombinedWorkspaceContent(selected);
    assert.equal(observed,3,'only explicit unclean recovery audits physical extents');
    assert.equal(store.status().storedBytes,original.storedBytes);assert.equal(store.status().objectCount,3);
    await store.close();observed=0;
    store=await openCombinedWorkspaceContent(selected);
    assert.equal(observed,0,'clean ordinary opening never repeats that history census');
  }finally{fsPromises.lstat=originalLstat;syncBuiltinESMExports();}
});

test('semantic metadata commits its payload and final names without intermediate custody persistence', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-commit-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const synced: string[] = [];
  store = await openCombinedWorkspaceContent(configuration(directory));
  interceptPublicationDirectorySync(t, directory, async (path, sync) => { synced.push(path); await sync(); });
  const originalOpen = fsPromises.open;
  let fileSyncs = 0, fileCloses = 0;
  fsPromises.open = async function(...args) {
    const [path] = args;
    const handle = await originalOpen(...args);
    if (String(path).startsWith(join(directory, 'publication', 'staging') + sep)) {
      const sync = handle.sync, close = handle.close;
      handle.sync = function() { fileSyncs++; return Reflect.apply(sync, this, []); };
      handle.close = function() { fileCloses++; return Reflect.apply(close, this, []); };
    }
    return handle;
  };
  syncBuiltinESMExports();
  try {
    synced.length = 0;
    const stored = await store.putSemantic(contract.wire, contract.identity);
    assert.equal(stored.semanticCid, contract.identity);
    assert.equal(fileSyncs, 1, 'only the original immutable payload is file-synced');
    assert.equal(fileCloses, 1, 'its same native FD closes before publication');
    assert.deepEqual(synced.map(path => path.slice(join(directory, 'publication').length + 1)),
      ['objects', 'contracts']);
    assert.deepEqual(await readdir(join(directory, 'publication', 'prepared-custody')), []);
    assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
    assert.equal(store.status().objectCount, 1);
    assert.equal(store.status().storedBytes, Buffer.byteLength(contract.wire));
    const alias = aliasPath(directory, contract.identity);
    const physical = await fsPromises.stat(objectPath(directory, contract.wire), {bigint: true});
    const linked = await fsPromises.stat(alias, {bigint: true});
    assert.deepEqual([linked.dev, linked.ino], [physical.dev, physical.ino]);
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));

    const exec = DatabaseSync.prototype.exec;
    let repeatedCommits = 0;
    const repeat = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = Reflect.apply(exec, this, [sql]);
      if (sql === 'COMMIT') repeatedCommits++;
      return result;
    });
    try {
      for (let attempt = 0; attempt < 2; attempt++) {
        assert.deepEqual(await store.putSemantic(contract.wire, contract.identity), {
          semanticCid: contract.identity,
          physical: {...stored.physical, created: false},
          created: false,
        });
      }
      assert.equal(repeatedCommits, 0);
    } finally {
      repeat.mock.restore();
    }
    assert.equal(fileSyncs, 1);
    assert.equal(store.status().objectCount, 1);
    assert.equal(store.status().storedBytes, Buffer.byteLength(contract.wire));
    const retained = await fsPromises.stat(alias, {bigint: true});
    assert.deepEqual([retained.dev, retained.ino], [linked.dev, linked.ino]);
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));
    await store.close();
    assert.equal(physicalObjects(directory), 1, 'close seals exactly the one acknowledged physical allocation');

    synced.length = 0;
    store = await openCombinedWorkspaceContent(configuration(directory));
    assert.deepEqual(await readdir(join(directory, 'publication', 'prepared-custody')), []);
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));
    assert.deepEqual(synced, [], 'empty recovery acknowledges neither payload nor contract directories');

    const next = control.seal('run_invocation', JSON.stringify({
      version: 'actql-run-invocation/0.1', invocation_template_cid: cid('next template'),
      observation_set_cid: cid('observations'),
    }));
    assert.equal((await store.putSemantic(next.wire, next.identity)).created, true);
    assert.deepEqual(synced, [join(directory, 'publication', 'objects'), join(directory, 'publication', 'contracts')]);
    assert.deepEqual(await readFile(aliasPath(directory, next.identity)), Buffer.from(next.wire));
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));
  } finally {
    fsPromises.open = originalOpen;
    syncBuiltinESMExports();
  }
});

for (const boundary of ['objects', 'contracts'] as const) {
  test(`current Store reconciles an original semantic write after a failed ${boundary} acknowledgement`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-directory-ack-'));
    const selected = configuration(directory);
    let store = await openCombinedWorkspaceContent(selected);
    let refuse = true, passed = false;
    t.after(async () => {
      refuse = false;
      await store.close();
      if (passed) await rm(directory, {recursive: true});
      else t.diagnostic(`Original semantic acknowledgement retained at ${directory}`);
    });
    const physical = objectPath(directory, contract.wire);
    const alias = aliasPath(directory, contract.identity);
    const bytes = Buffer.from(contract.wire);
    const charged = {closed: false, storedBytes: bytes.length, objectCount: 1};
    const empty = {closed: false, storedBytes: 0, objectCount: 0};
    const primary = Object.assign(new Error('original directory acknowledgement failed'), {code: 'EIO'});
    let acknowledgements = 0;
    interceptPublicationDirectorySync(t, directory, async (path, sync) => {
      if (path === join(directory, 'publication', boundary)) {
        if (refuse) throw primary;
        acknowledgements++;
      }
      await sync();
    });

    let failure: PendingPublication | undefined;
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => {
      failure = error as PendingPublication;
      assert.equal((error as Error & {primaryFailure: unknown}).primaryFailure, primary);
      assert.equal(failure.cleanupHandle.status().pending, true);
      return true;
    });
    assert(failure);
    const original = await fsPromises.stat(physical, {bigint: true});
    assert.deepEqual(store.status(), charged);
    await assert.rejects(store.closeContentStore(), error => error === primary);
    assert.equal(failure.cleanupHandle.status().pending, true);
    assert.deepEqual(store.status(), charged);

    refuse = false;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.ok(acknowledgements > 0);
    if (boundary === 'objects') {
      await assert.rejects(readFile(alias), {code: 'ENOENT'});
      await assert.rejects(readFile(physical), {code: 'ENOENT'});
      assert.deepEqual(store.status(), empty);
    } else {
      const retained = await fsPromises.stat(alias, {bigint: true});
      assert.deepEqual([retained.dev, retained.ino], [original.dev, original.ino]);
      assert.deepEqual(await readFile(alias), bytes);
      assert.deepEqual(store.status(), charged);
    }
    assert.equal(await store.close(), true);

    store = await openCombinedWorkspaceContent(selected);
    const observed = await store.putSemantic(contract.wire, contract.identity);
    assert.equal(observed.created, boundary === 'objects');
    assert.deepEqual(await readFile(alias), bytes);
    assert.deepEqual(store.status(), charged);
    assert.equal(await store.close(), true);
    passed = true;
  });
}

test('semantic publication rolls back a refused physical preparation before the same body can retry', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-preparation-refusal-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const prepare = DatabaseSync.prototype.prepare;
  const exec = DatabaseSync.prototype.exec;
  const failure = Object.assign(new Error('refused semantic preparation row'), {code: 'EIO'});
  const attempts: SQLInputValue[][] = [];
  const outcomes: string[] = [];
  const pending = new Set<DatabaseSync>();
  let armed = false;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (sql === 'INSERT INTO physical_object_preparations VALUES(?,?,?,?,?)') {
      const owner = this;
      const run = statement.run;
      t.mock.method(statement, 'run', function(this: StatementSync, ...args: SQLInputValue[]) {
        const result = Reflect.apply(run, this, args);
        if (!armed) return result;
        assert.equal(result.changes, 1);
        attempts.push(args);
        pending.add(owner);
        if (attempts.length === 1) throw failure;
        return result;
      });
    }
    return statement;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if ((sql === 'ROLLBACK' || sql === 'COMMIT') && pending.delete(this)) outcomes.push(sql);
    return result;
  });

  store = await openCombinedWorkspaceContent(configuration(directory));
  const sibling = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('template'),
    observation_set_cid: cid('sibling observations'),
  }));
  await store.putSemantic(sibling.wire, sibling.identity);
  const siblingAlias = aliasPath(directory, sibling.identity);
  const siblingPayload = objectPath(directory, sibling.wire);
  const siblingOriginal = await fsPromises.stat(siblingPayload, {bigint: true});
  const originalUsage = store.status();
  const originalCatalogCount = physicalObjects(directory);
  const preparations = () => {
    const observed = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {return observed.prepare('SELECT cid FROM physical_object_preparations ORDER BY cid').all();}
    finally {observed.close();}
  };
  const originalPreparations = preparations();
  const originalObjects = await readdir(join(directory, 'publication', 'objects'));
  const originalContracts = await readdir(join(directory, 'publication', 'contracts'));
  assert.equal(originalUsage.objectCount, 1);
  assert.equal(originalUsage.storedBytes, Buffer.byteLength(sibling.wire));

  armed = true;
  await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => error === failure);
  assert.deepEqual(outcomes, ['ROLLBACK']);
  assert.deepEqual(store.status(), originalUsage);
  assert.equal(physicalObjects(directory), originalCatalogCount);
  assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), originalObjects);
  assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')), originalContracts);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  assert.deepEqual(preparations(), originalPreparations);

  await store.putSemantic(contract.wire, contract.identity);
  assert.deepEqual(outcomes, ['ROLLBACK', 'COMMIT']);
  const original = [cid(contract.wire), Buffer.byteLength(contract.wire), contract.identity];
  assert.deepEqual(attempts.map(([physicalCid, bytes, , , identity]) => [physicalCid, bytes, identity]),
    [original, original]);
  assert.equal(store.status().objectCount, originalUsage.objectCount + 1);
  assert.equal(store.status().storedBytes, originalUsage.storedBytes + Buffer.byteLength(contract.wire));
  assert.deepEqual(await readFile(aliasPath(directory, contract.identity)), Buffer.from(contract.wire));
  assert.deepEqual(await readFile(siblingAlias), Buffer.from(sibling.wire));
  const retained = await fsPromises.stat(siblingPayload, {bigint: true});
  assert.deepEqual([retained.dev, retained.ino], [siblingOriginal.dev, siblingOriginal.ino]);
  await store.close();
  store = undefined;
  assert.equal(physicalObjects(directory), 2);
});

test('semantic metadata retains the same failed native close before publication or capacity retirement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-close-'));
  let store: Store | undefined, retained: FileHandle | undefined, originalFailure: PendingPublication | undefined;
  let refuse = true;
  t.after(async () => {
    refuse = false;
    await originalFailure?.cleanupHandle.retry();
    await store?.close();
    await rm(directory, {recursive: true});
  });
  store = await openCombinedWorkspaceContent(configuration(directory));
  const originalOpen = fsPromises.open;
  let acquisitions = 0;
  fsPromises.open = async function(...args) {
    const [path] = args;
    const handle = await originalOpen(...args);
    if (String(path).startsWith(join(directory, 'publication', 'staging') + sep)) {
      acquisitions++;
      retained = handle;
      const close = handle.close;
      // A false completion is the deliberate invalid close response.
      handle.close = (function(this: FileHandle) {
        return refuse ? Promise.resolve(false) : close.call(this);
      }) as FileHandle['close'];
    }
    return handle;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => {
      originalFailure = error as PendingPublication;
      return originalFailure.cleanupPending === true && originalFailure.cleanupHandle.status().pending === true;
    });
    assert(retained && originalFailure);
    assert.ok(retained.fd >= 0);
    assert.equal(store.status().objectCount, 1, 'the original writer still holds its object reservation');
    assert.equal(physicalObjects(directory), 0, 'reserved capacity is not a published object');
    assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')), []);
    await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
    refuse = false;
    assert.equal((await originalFailure.cleanupHandle.retry()).pending, false);
    assert.equal(retained.fd, -1);
    assert.equal(acquisitions, 1, 'cleanup never reopens or repeats a write');
    assert.equal(physicalObjects(directory), store.status().objectCount);
  } finally {
    fsPromises.open = originalOpen;
    syncBuiltinESMExports();
  }
});

test('a lost original object-link reply retires only its same generation after actual unlink acknowledgement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-link-reply-'));
  let store: Store, selectedObject: PathLike | undefined, originalState: Stats | undefined;
  let retirementAcked = false;
  const retirement: string[] = [];
  store = await openCombinedWorkspaceContent({...configuration(directory), maxObjects: 1});
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
      const retiring = path === join(directory, 'publication', 'objects') && retirement.includes('unlink-returned') && !retirementAcked;
      if (retiring) assert.equal(store.status().objectCount, 1, 'unlink alone cannot release the original quota');
      await sync();
      if (retiring) {retirement.push('objects-directory-ack'); retirementAcked = true;}
  });
  t.after(async () => { await store.close(); await rm(directory, {recursive: true}); });
  const originalLink = fsPromises.link, originalUnlink = fsPromises.unlink;
  const primary = Object.assign(new Error('lost original link reply'), {code: 'EIO'});
  let lost = false;
  fsPromises.link = async function(from, to) {
    const result = await originalLink(from, to);
    if (!lost && String(to).startsWith(join(directory, 'publication', 'objects') + sep)) {
      lost = true;
      selectedObject = to;
      originalState = await fsPromises.lstat(to);
      throw primary;
    }
    return result;
  };
  fsPromises.unlink = async function(path) {
    if (path === selectedObject) {
      const state = await fsPromises.lstat(path);
      assert(originalState);
      assert.equal(state.dev, originalState.dev);
      assert.equal(state.ino, originalState.ino);
      retirement.push('same-generation-unlink');
    }
    const result = await originalUnlink(path);
    if (path === selectedObject) retirement.push('unlink-returned');
    return result;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => error === primary);
    assert.equal(lost, true);
    assert.deepEqual(retirement, ['same-generation-unlink', 'unlink-returned', 'objects-directory-ack']);
    assert.equal(store.status().objectCount, 0,
      'only the confirmed original reclamation releases its charge');
    assert.equal(physicalObjects(directory), store.status().objectCount);
    assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), []);
    assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')), []);
    const stored = await store.putSemantic(contract.wire, contract.identity);
    assert('physical' in stored);
    assert.equal(stored.physical.created, true, 'a completed reclamation is not an existing adopted allocation');
    assert.equal(store.status().objectCount, 1);
  } finally {
    fsPromises.link = originalLink;
    fsPromises.unlink = originalUnlink;
    syncBuiltinESMExports();
  }
});

test('combined semantic cleanup keeps the original charge while an extra link remains', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-borrowed-link-'));
  const store = await openCombinedWorkspaceContent({...configuration(directory), maxObjects: 1});
  const physical = objectPath(directory, contract.wire);
  const alias = aliasPath(directory, contract.identity);
  const borrowed = join(directory, 'borrowed-original');
  const link = fsPromises.link;
  const primary = Object.assign(new Error('semantic alias refused with an extra link'), {code: 'EIO'});
  let failure: PendingPublication | undefined;
  let passed = false;
  t.after(async () => {
    await rm(borrowed, {force: true});
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original semantic cleanup evidence retained at ${directory}`);
  });
  fsPromises.link = async function(from, to) {
    if (to !== alias) return link(from, to);
    await link(from, borrowed);
    throw primary;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => {
      assert.equal((error as Error).cause, primary);
      failure = error as PendingPublication;
      return failure.cleanupPending === true;
    });
  } finally {
    fsPromises.link = link;
    syncBuiltinESMExports();
  }
  assert(failure);
  const original = await fsPromises.lstat(physical);
  const retained = await fsPromises.lstat(borrowed);
  assert.deepEqual([retained.dev, retained.ino, retained.nlink], [original.dev, original.ino, 2]);
  assert.deepEqual(await readFile(borrowed), Buffer.from(contract.wire));
  await assert.rejects(readFile(alias), {code: 'ENOENT'});
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(store.status(), {closed: false, storedBytes: Buffer.byteLength(contract.wire), objectCount: 1});
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});

  await fsPromises.unlink(borrowed);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  await assert.rejects(readFile(physical), {code: 'ENOENT'});
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.equal(physicalObjects(directory), 0);
  assert.equal(await store.close(), true);
  passed = true;
});

test('a failed semantic alias cannot reclaim separately adopted combined Store bytes', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-adopted-object-'));
  const selected = configuration(directory);
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original adopted payload evidence retained at ${directory}`);
  });
  const physical = objectPath(directory, contract.wire);
  const alias = aliasPath(directory, contract.identity);
  const bytes = Buffer.from(contract.wire);
  const primary = Object.assign(new Error('semantic alias refused after independent adoption'), {code: 'EIO'});
  const adopted = await retainContentHolding(store, 'independent custody', bytes);
  const original = await fsPromises.lstat(physical);
  const other = {...adopted, holding_cid: cid('other custody during alias creation')};
  const link = fsPromises.link;
  fsPromises.link = async (from, to) => {
    if (to !== alias) return link(from, to);
    await assert.rejects(store.commitPhysicalHolding(other, [], [adopted.holding_cid]),
      {code: 'PublicationStoreCleanupPending'});
    throw primary;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => error === primary);
  } finally {
    fsPromises.link = link;
    syncBuiltinESMExports();
  }
  assert.deepEqual(await store.inspectPhysicalHolding(adopted.holding_cid), adopted);
  assert.equal(await store.inspectPhysicalHolding(other.holding_cid), undefined);
  await assert.rejects(readFile(alias), {code: 'ENOENT'});
  assert.deepEqual(await readdir(join(directory, 'publication', 'prepared-custody')), []);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  assert.equal(await store.close(), true);

  store = await openCombinedWorkspaceContent(selected);
  const cold = await fsPromises.lstat(physical);
  assert.deepEqual([cold.dev, cold.ino], [original.dev, original.ino]);
  assert.deepEqual(store.status(), {closed: false, storedBytes: bytes.length, objectCount: 1});
  const chunks: Buffer[] = [];
  await store.consumePhysicalHolding(adopted.holding_cid, 0, chunk => { chunks.push(Buffer.from(chunk)); });
  assert.deepEqual(Buffer.concat(chunks), bytes);
  assert.deepEqual(await store.commitPhysicalHolding(other, [], [adopted.holding_cid]),
    {record: other, created: true});
  assert.deepEqual(store.status(), {closed: false, storedBytes: bytes.length, objectCount: 1});
  assert.equal(await store.close(), true);
  passed = true;
});

for (const afterCommit of [false, true]) {
  test(`combined semantic cleanup settles its original after a ${afterCommit ? 'lost' : 'refused'} COMMIT`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-settlement-'));
    const selected = {...configuration(directory), maxObjects: 2};
    const physicalCid = cid(contract.wire);
    const physical = objectPath(directory, contract.wire);
    const alias = aliasPath(directory, contract.identity);
    const primary = Object.assign(new Error('original semantic alias refused'), {code: 'EIO'});
    const interruption = Object.assign(new Error('original settlement COMMIT unavailable'), {code: 'EIO'});
    const preparations: SQLInputValue[][] = [];
    let settling: DatabaseSync | undefined, committed = 0, interrupted = false, removals = 0;
    const prepare = DatabaseSync.prototype.prepare, exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
      const owner = this, statement = prepare.call(this, sql);
      const run: (this: StatementSync, ...args: SQLInputValue[]) => StatementResultingChanges = statement.run;
      if (sql === 'DELETE FROM physical_object_preparations WHERE cid=? AND device=? AND inode=?') {
        t.mock.method(statement, 'run', function(this: StatementSync, ...args: SQLInputValue[]) {
          const result = run.apply(this, args);
          if (args[0] === physicalCid && result.changes === 1) {
            settling = owner;
            preparations.push(args);
          }
          return result;
        });
      }
      return statement;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (sql !== 'COMMIT' || settling !== this) return exec.call(this, sql);
      settling = undefined;
      if (interrupted || afterCommit) {
        exec.call(this, sql);
        committed++;
      }
      if (!interrupted) {
        interrupted = true;
        throw interruption;
      }
    });
    let store = await openCombinedWorkspaceContent(selected), failure: PendingPublication | undefined;
    let passed = false;
    t.after(async () => {
      if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
      await store.close();
      if (passed) await rm(directory, {recursive: true});
      else t.diagnostic(`Original settlement evidence retained at ${directory}`);
    });
    const siblingPayload = 'independent retained payload';
    const sibling = await retainContentHolding(store, 'settlement sibling', Buffer.from(siblingPayload));
    const siblingPath = objectPath(directory, siblingPayload);
    const siblingBefore = await fsPromises.lstat(siblingPath);
    const originalUsage = store.status();
    const link = fsPromises.link, unlink = fsPromises.unlink;
    fsPromises.link = async (from, to) => {
      if (to === alias) throw primary;
      return link(from, to);
    };
    fsPromises.unlink = async path => {
      if (path === physical) removals++;
      return unlink(path);
    };
    syncBuiltinESMExports();
    try {
      await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => {
        assert.equal((error as Error).cause, primary);
        failure = error as PendingPublication;
        return failure.cleanupPending === true;
      });
      assert(interrupted && failure);
      assert.equal(removals, 1);
      assert.equal(committed, afterCommit ? 1 : 0);
      const first = failure.cleanupHandle.retry();
      assert.strictEqual(failure.cleanupHandle.retry(), first);
      assert.equal((await first).pending, false);
      assert.equal(committed, 1);
      assert.equal(removals, 1);
      assert.deepEqual(preparations, afterCommit ? [preparations[0]] : [preparations[0], preparations[0]]);
    } finally {
      fsPromises.link = link;
      fsPromises.unlink = unlink;
      syncBuiltinESMExports();
    }
    await assert.rejects(readFile(physical), {code: 'ENOENT'});
    await assert.rejects(readFile(alias), {code: 'ENOENT'});
    assert.deepEqual(store.status(), originalUsage);
    assert.equal(await store.close(), true);
    store = await openCombinedWorkspaceContent(selected);
    assert.deepEqual(store.status(), originalUsage);
    assert.deepEqual(await store.inspectPhysicalHolding(sibling.holding_cid), sibling);
    const siblingAfter = await fsPromises.lstat(siblingPath);
    assert.deepEqual([siblingAfter.dev, siblingAfter.ino], [siblingBefore.dev, siblingBefore.ino]);
    assert.deepEqual(await readFile(siblingPath), Buffer.from(siblingPayload));
    assert.equal(physicalObjects(directory), 1);
    using persisted = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    assert.equal(persisted.prepare('SELECT cid FROM physical_object_preparations WHERE cid=?').get(physicalCid), undefined);
    assert.equal(await store.close(), true);
    passed = true;
  });
}

test('cold recovery reclaims only the acknowledged unpublished original before new admission', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-cold-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const selected = {...configuration(directory), maxObjects: 2};
  const completed = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('completed template'),
    observation_set_cid: cid('observations'),
  }));
  const completedAlias = aliasPath(directory, completed.identity);
  const completedObject = objectPath(directory, completed.wire);
  store = await openCombinedWorkspaceContent(selected);
  await store.putSemantic(completed.wire, completed.identity);
  const completedState = await fsPromises.lstat(completedObject);
  await store.close();
  store = undefined;
  const child = spawnSync(process.execPath, [recovery, JSON.stringify({
    cut: 'before-publish', selection: selected, identity: contract.identity, wire: contract.wire,
  })], {encoding: 'utf8', timeout: 10000, maxBuffer: 65536});
  assert.equal(child.status, 0, child.stderr);
  assert.equal(child.signal, null);
  assert.equal(child.stdout, 'ORIGINAL_OBJECT_DURABLE');
  assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')),
    [completed.identity.slice(7) + '.json']);
  const originalObject = objectPath(directory, contract.wire);
  const originalState = await fsPromises.lstat(originalObject);
  assert.deepEqual(await fsPromises.readFile(originalObject), Buffer.from(contract.wire));
  const originalUnlink = fsPromises.unlink, retirement: string[] = [];
  let retirementAcked = false;
  fsPromises.unlink = async function(path) {
    if (path === originalObject) {
      const state = await fsPromises.lstat(path);
      assert.equal(state.dev, originalState.dev);
      assert.equal(state.ino, originalState.ino);
      retirement.push('same-generation-unlink');
    }
    const result = await originalUnlink(path);
    if (path === originalObject) retirement.push('unlink-returned');
    return result;
  };
  syncBuiltinESMExports();
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
    await sync();
    if (path === join(directory, 'publication', 'objects') && retirement.includes('unlink-returned') && !retirementAcked) {
      retirement.push('objects-directory-ack'); retirementAcked = true;
    }
  });
  try {
    store = await openCombinedWorkspaceContent(selected);
  } finally {
    fsPromises.unlink = originalUnlink;
    syncBuiltinESMExports();
  }
  assert.deepEqual(retirement, ['same-generation-unlink', 'unlink-returned', 'objects-directory-ack']);
  assert.equal(store.status().objectCount, 1);
  assert.equal(store.status().storedBytes, Buffer.byteLength(completed.wire));
  assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), [cid(completed.wire).slice(7)]);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  await assert.rejects(store.putSemantic(contract.wire, completed.identity),
    {code: 'PublicationSemanticIdentityConflict'});
  assert.equal(store.status().objectCount, 1);
  const stored = await store.putSemantic(contract.wire, contract.identity);
  assert('physical' in stored);
  assert.equal(stored.physical.created, true);
  assert.equal(store.status().objectCount, 2);
  const extra = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('extra template'),
    observation_set_cid: cid('observations'),
  }));
  await assert.rejects(store.putSemantic(extra.wire, extra.identity), {code: 'PublicationStoreObjectLimit'});
  await store.close();
  store = undefined;

  store = await openCombinedWorkspaceContent(selected);
  assert.equal(store.status().objectCount, 2);
  assert.equal(store.status().storedBytes, Buffer.byteLength(completed.wire) + Buffer.byteLength(contract.wire));
  assert.deepEqual(await readFile(completedAlias), Buffer.from(completed.wire));
  assert.deepEqual(await readFile(aliasPath(directory, contract.identity)), Buffer.from(contract.wire));
  const retainedState = await fsPromises.lstat(completedObject);
  assert.deepEqual([retainedState.dev, retainedState.ino], [completedState.dev, completedState.ino]);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
});

test('cold recovery retains the original semantic alias after its directory acknowledgement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-alias-cold-'));
  const selected = {...configuration(directory), maxObjects: 1};
  let store: Store | undefined;
  let passed = false;
  t.after(async () => {
    await store?.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original acknowledged semantic alias retained at ${directory}`);
  });
  const child = spawnSync(process.execPath, [recovery, JSON.stringify({
    cut: 'after-alias-sync', selection: selected, identity: contract.identity, wire: contract.wire,
  })], {encoding: 'utf8', timeout: 10000, maxBuffer: 65536});
  assert.equal(child.status, 0, child.stderr);
  assert.equal(child.signal, null);
  assert.equal(child.stdout, 'ORIGINAL_ALIAS_DURABLE');

  const physical = objectPath(directory, contract.wire);
  const alias = aliasPath(directory, contract.identity);
  const before = await fsPromises.stat(physical, {bigint: true});
  const originalAlias = await fsPromises.stat(alias, {bigint: true});
  assert.deepEqual([originalAlias.dev, originalAlias.ino], [before.dev, before.ino]);

  store = await openCombinedWorkspaceContent(selected);
  assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));
  assert.deepEqual(await readFile(physical), Buffer.from(contract.wire));
  assert.deepEqual(store.status(), {closed: false, storedBytes: Buffer.byteLength(contract.wire), objectCount: 1});
  const observed = await store.putSemantic(contract.wire, contract.identity);
  assert.equal(observed.created, false);
  assert.equal(store.status().objectCount, 1);
  for (const path of [physical, alias]) {
    const after = await fsPromises.stat(path, {bigint: true});
    assert.deepEqual([after.dev, after.ino], [before.dev, before.ino]);
  }
  assert.deepEqual(await readdir(join(directory, 'publication', 'prepared-custody')), []);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  assert.equal(await store.close(), true);
  assert.equal(physicalObjects(directory), 1);
  passed = true;
});

test('cold recovery returns the capacity of an abandoned sealed preparation', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-abandoned-prepared-payload-'));
  const payload = 'abandoned prepared payload';
  const siblingPayload = 'retained independent payload';
  const selected = {...configuration(directory), maxObjects: 2,
    capacityBytes: Buffer.byteLength(payload) + Buffer.byteLength(siblingPayload)};
  let store = await openCombinedWorkspaceContent(selected);
  let passed = false;
  t.after(async () => {
    await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original abandoned payload evidence retained at ${directory}`);
  });
  const sibling = await retainContentHolding(store, 'retained sibling', Buffer.from(siblingPayload));
  const siblingPath = objectPath(directory, siblingPayload);
  const before = await fsPromises.lstat(siblingPath);
  assert.equal(await store.close(), true);
  const child = spawnSync(process.execPath, [recovery, JSON.stringify({
    cut: 'sealed-preparation', selection: selected, payload,
  })], {encoding: 'utf8', timeout: 10000, maxBuffer: 65536});
  assert.equal(child.status, 0, child.stderr);
  assert.equal(child.signal, null);
  assert.equal(child.stdout, cid(payload));
  const abandoned = objectPath(directory, payload);
  const custody = join(directory, 'publication', 'prepared-custody');
  assert.deepEqual(await readFile(abandoned), Buffer.from(payload));
  assert.equal((await readdir(custody)).length, 1);

  store = await openCombinedWorkspaceContent(selected);
  await assert.rejects(readFile(abandoned), {code: 'ENOENT'});
  assert.deepEqual(await readdir(custody), []);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  assert.deepEqual(store.status(), {closed: false, storedBytes: Buffer.byteLength(siblingPayload), objectCount: 1});
  assert.deepEqual(await store.inspectPhysicalHolding(sibling.holding_cid), sibling);
  const after = await fsPromises.lstat(siblingPath);
  assert.deepEqual([after.dev, after.ino], [before.dev, before.ino]);
  assert.deepEqual(await readFile(siblingPath), Buffer.from(siblingPayload));

  await retainContentHolding(store, 'replacement custody for the same bytes', Buffer.from(payload));
  assert.deepEqual(store.status(), {closed: false, storedBytes: selected.capacityBytes, objectCount: 2});
  assert.equal(await store.close(), true);
  passed = true;
});
