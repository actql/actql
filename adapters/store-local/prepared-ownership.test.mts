import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import assert from 'node:assert/strict';
import {mkdir, readFile, readdir, rename, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';
import {DatabaseSync} from 'node:sqlite';
import {createHostJournalDirectoryInspector} from '../host-node/host-journal-directory.mjs';
import {openCombinedSqliteTestJournal} from '../host-node/fixtures/combined-sqlite-journal.fixture.mjs';
import {openLocalPublicationStore, prepareLocalPublicationStoreOwnership,
  assertOriginalPreparedLocalPublicationStoreOwnership,
  closePreparedLocalPublicationStoreOwnership, captureOriginalLocalExecutionOwner} from './publication-store.mjs';

const bounds = Object.freeze({maxWireBytes: 16384, maxDirectoryEntries: 64});
async function fixture() {
  const scratch = await createOwnedScratch({parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'prepared-store-owner-', label: 'actual prepared Store ownership, explicit resource/control fixture'});
  const directory = join(scratch.path, 'publication');
  const configuration = {directory, storeAuthorityCid: 'sha256:' + 'a'.repeat(64),
    capacityBytes: 65536, maxObjectBytes: 4096, maxObjects: 8,
    maxContractNodes: 100, maxContractDepth: 10};
  return {scratch, directory, configuration, control: createPublicationContractControlFixture()};
}
type Fixture = Awaited<ReturnType<typeof fixture>>;
const adopt = (f: Fixture, original: object, configuration = f.configuration) =>
  openLocalPublicationStore(configuration, f.control, undefined, undefined, original);

// Explicit directory operations test nominal forwarding/custody, not a native
// close ACK or an operational facility. The Root diagnostic separately uses
// the retained matching Darwin native artifact.
function selectedDirectory({names = [], outcome = 'closed', maxInspections = 8}: {
  names?: string[]; outcome?: 'closed' | 'unknown'; maxInspections?: number;
} = {}) {
  let opens = 0, closes = 0, next = 0;
  const handle = {};
  const native = {
    open() { opens++; next = 0; return handle; },
    next(original: object) { assert.strictEqual(original, handle);
      return next === names.length ? null : Buffer.from(names[next++]); },
    current(original: object) { assert.strictEqual(original, handle); },
    close(original: object) { assert.strictEqual(original, handle); closes++; return {outcome}; },
  };
  return {inspect: createHostJournalDirectoryInspector(native,
    {maxEntries: 64, maxNameBytes: 1024, maxWork: 65536, maxInspections}, () => {}),
    counts: () => ({opens, closes})};
}

test('selected Store preparation refuses a foreign or mismatched inspector before filesystem work', async () => {
  const f = await fixture();
  let calls = 0;
  await assert.rejects(prepareLocalPublicationStoreOwnership(f.directory, bounds, undefined,
    () => { calls++; return []; }), {code: 'HostJournalDirectoryUnavailable'});
  const selected = selectedDirectory();
  await assert.rejects(prepareLocalPublicationStoreOwnership(f.directory,
    {...bounds, maxDirectoryEntries: 63}, undefined, selected.inspect),
  {code: 'HostJournalDirectoryUnavailable'});
  assert.equal(calls, 0);
  assert.deepEqual(selected.counts(), {opens: 0, closes: 0});
  await assert.rejects(readdir(f.directory), {code: 'ENOENT'});
  f.scratch.passed();
});

test('Store adoption retains the prepared native reader and does not refill its history', async () => {
  const f = await fixture(), selected = selectedDirectory({maxInspections: 1});
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds, undefined, selected.inspect);
  assert.deepEqual(selected.counts(), {opens: 1, closes: 1});
  await assert.rejects(adopt(f, original), {code: 'HostJournalDirectoryUnavailable'});
  assert.deepEqual(selected.counts(), {opens: 1, closes: 1});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  f.scratch.passed();
});

test('Store preparation propagates the same native consumed-close Unknown without reopening or retrying close', async () => {
  const f = await fixture(), selected = selectedDirectory({outcome: 'unknown'});
  const observed: {retry?: () => unknown} = {};
  await assert.rejects(prepareLocalPublicationStoreOwnership(f.directory, bounds, undefined, selected.inspect),
    error => {
      assert.ok(error instanceof Error && 'code' in error && 'cleanupHandle' in error);
      const handle = error.cleanupHandle;
      assert.ok(handle && typeof handle === 'object' &&
        'retry' in handle && typeof handle.retry === 'function');
      const retry = handle.retry;
      observed.retry = () => Reflect.apply(retry, handle, []);
      return error.code === 'HostJournalDirectoryCleanupPending';
    });
  assert.ok(observed.retry);
  for (let index = 0; index < 2; index++) {
    const result: unknown = observed.retry();
    assert.ok(result && typeof result === 'object' && 'pending' in result);
    assert.equal(result.pending, true);
  }
  assert.deepEqual(selected.counts(), {opens: 1, closes: 1});
  assert.deepEqual(await readdir(f.directory), []);
  f.scratch.passed();
});

test('shared prepared exclusion survives Store cleanup until the same native Journal closes', async t => {
  const f = await fixture();
  const path = join(f.scratch.path, 'client.sqlite3');
  const close = DatabaseSync.prototype.close;
  const cause = new Error('OriginalJournalClosePending');
  let permitted = false, refused = 0;
  const fault = t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    if (!permitted && this.isOpen && this.location('main') === path) {
      refused++;
      throw cause;
    }
    return close.call(this);
  });
  const journal = openCombinedSqliteTestJournal(path, {maxDatabaseBytes: 1024 * 1024,
    primarySqlLimits: {maxPreparedStatements: 1000, maxSqlBytes: 65536, maxTotalSqlBytes: 1024 * 1024},
    primaryExecutionLimits: {maxParameters: 64, maxParameterBytes: 65536, maxResultRows: 1000},
    maxWalFrames: 200000});
  const dependency = Object.freeze({status() {
    assert.strictEqual(this, dependency);
    return Object.freeze({pending: journal.primary.physicalOriginal !== undefined ||
      !journal.observation.observationDatabaseClosed});
  }});
  try {
    const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds, dependency);
    const store = await adopt(f, original);
    assert.throws(() => journal.close(), error => error === cause);
    assert.equal(refused, 1);
    assert(journal.primary.physicalOriginal);
    await assert.rejects(store.close(), {code: 'PublicationStoreCleanupPending'});
    assertStoreOwnerHeld(f.directory);
    assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, true);
    fault.mock.restore();
    permitted = true;
    journal.close();
    assert.equal(journal.primary.physicalOriginal, undefined);
    assert.equal(await store.close(), true);
    assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
    assertStoreOwnerAvailable(f.directory);
  } finally {permitted = true; journal.close();}
  f.scratch.passed();
});

test('prepared dependency keeps its captured receiver and refuses ambiguous or failed close observations', async () => {
  const f = await fixture();
  const cause = new Error('OriginalDependencyObservationUnknown');
  let observation: unknown;
  let failure = true, calls = 0;
  const dependency = {status() {
    assert.strictEqual(this, dependency);
    calls++;
    if (failure) throw cause;
    return observation;
  }};
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds, dependency);
  dependency.status = () => ({pending: false});
  await assert.rejects(closePreparedLocalPublicationStoreOwnership(original), error => error === cause);
  failure = false;
  for (const value of [undefined, {}, true, {pending: true},
    Object.create({pending: false}), Object.defineProperty({}, 'pending', {
      get() {throw new Error('MustNotReadAccessor');},
    })]) {
    observation = value;
    await assert.rejects(closePreparedLocalPublicationStoreOwnership(original),
      {code: 'PublicationStoreCleanupPending'});
    assertStoreOwnerHeld(f.directory);
  }
  observation = Object.freeze({pending: false});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  assert.equal(calls, 8);
  f.scratch.passed();
});

// Physical ownership/format/custody only. No operational Resource issuer or
// new Store/key/Account authority follows from this explicit fixture.
test('fresh prepared owner remains nominal and refuses a competing Store', async () => {
  const f = await fixture();
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  assertOriginalPreparedLocalPublicationStoreOwnership(original, f.directory);
  assert.throws(() => assertOriginalPreparedLocalPublicationStoreOwnership({...original}, f.directory),
    {code: 'PublicationStoreOwnershipLost'});
  await assert.rejects(openLocalPublicationStore(f.configuration, f.control),
    {code: 'PublicationStoreBusy'});
  const names = await readdir(f.directory);
  assert(names.length > 0 && names.every(isNodeStoreOwnerArtifact));
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  assertStoreOwnerAvailable(f.directory);
  f.scratch.passed();
});

test('same original fresh owner is adopted once and only Store close releases it', async () => {
  const f = await fixture();
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  const receipt = captureOriginalLocalExecutionOwner(original);
  const store = await adopt(f, original);
  assert.strictEqual(captureOriginalLocalExecutionOwner(original), receipt);
  await assert.rejects(adopt(f, original), {code: 'PublicationStoreOwnershipLost'});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, true);
  assertStoreOwnerHeld(f.directory);
  assert.equal(await store.close(), true);
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  await assert.rejects(adopt(f, original), {code: 'PublicationStoreOwnershipLost'});
  f.scratch.passed();
});

test('cold prepared owner preserves existing format and authority mismatch remains refused', async () => {
  const f = await fixture();
  await (await openLocalPublicationStore(f.configuration, f.control)).close();
  const wire = await readFile(join(f.directory, 'store.json'));
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  await assert.rejects(adopt(f, original, {...f.configuration, storeAuthorityCid: 'sha256:' + 'b'.repeat(64)}),
    {code: 'PublicationStoreAuthorityMismatch'});
  assert.deepEqual(await readFile(join(f.directory, 'store.json')), wire);
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  const next = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  await (await adopt(f, next)).close();
  assert.equal((await closePreparedLocalPublicationStoreOwnership(next)).pending, false);
  f.scratch.passed();
});

test('foreign owner-only prefix and copied original never gain the fresh-prefix exception', async () => {
  const f = await fixture();
  await mkdir(join(f.directory, 'owner'), {recursive: true});
  const wire = Buffer.from(JSON.stringify({version: 'actql-local-publication-store-owner/0.1',
    pid: process.pid, token: 'foreign-original'}));
  await writeFile(join(f.directory, 'owner', 'owner.json'), wire);
  await assert.rejects(prepareLocalPublicationStoreOwnership(f.directory, bounds),
    {code: 'UnknownPublicationStoreFormat'});
  await assert.rejects(adopt(f, Object.freeze({})), {code: 'PublicationStoreOwnershipLost'});
  assert.deepEqual(await readFile(join(f.directory, 'owner', 'owner.json')), wire);
  f.scratch.passed();
});

test('extra material in a prepared fresh prefix is still rejected without format repair', async () => {
  const f = await fixture();
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  await writeFile(join(f.directory, 'unclassified'), 'retained-original');
  await assert.rejects(adopt(f, original), {code: 'UnknownPublicationStoreFormat'});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  assert.equal(await readFile(join(f.directory, 'unclassified'), 'utf8'), 'retained-original');
  f.scratch.passed();
});

test('a replaced Store root refuses adoption and the original close does not retire a successor', async () => {
  const f = await fixture();
  const original = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  const receipt = captureOriginalLocalExecutionOwner(original);
  const parked = join(f.scratch.path, 'original-publication');
  await rename(f.directory, parked);
  const successor = await prepareLocalPublicationStoreOwnership(f.directory, bounds);
  const later = captureOriginalLocalExecutionOwner(successor);
  assert.notEqual(later.identity, receipt.identity);
  await assert.rejects(adopt(f, original), {code: 'PublicationStoreLeaseChanged'});
  await assert.rejects(readFile(join(f.directory, 'store.json')), {code: 'ENOENT'});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  assert.strictEqual(captureOriginalLocalExecutionOwner(successor), later);
  assertStoreOwnerHeld(f.directory);
  assert.equal((await closePreparedLocalPublicationStoreOwnership(successor)).pending, false);
  f.scratch.passed();
});
