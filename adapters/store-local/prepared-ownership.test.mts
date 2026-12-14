import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import assert from 'node:assert/strict';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {mkdir, readFile, readdir, rename, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {prepareCombinedWorkspacePublication}
  from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {isCanonicalJournalOpenFailure, prepareOrdinaryHostJournal}
  from '../host-node/ordinary-host-journal.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership, beginPreparedStoreAdoption,
  captureOriginalLocalExecutionOwner, closePreparedLocalPublicationStoreOwnership,
  prepareCanonicalLocalPublicationOwnership} from './prepared-publication-store-ownership.mjs';

const bounds = Object.freeze({maxWireBytes: 16384, maxDirectoryEntries: 64});

async function fixture() {
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: 'prepared-store-owner-', label: 'combined Publisher ownership'});
  const directory = join(scratch.path, 'publication');
  const configuration = {directory: scratch.path, capacityBytes: 65536, maxObjectBytes: 4096,
    maxObjects: 8, maxContractNodes: 100, maxContractDepth: 10};
  return {scratch, directory, configuration};
}

const prepared = (directory: string, dependency?: Readonly<{status(): unknown}>) =>
  prepareCanonicalLocalPublicationOwnership(directory, bounds, dependency);

for (const closeFailure of ['error', 'unconfirmed'] as const) {
  test(`Publisher exclusion survives ${closeFailure === 'error' ? 'a close error' : 'an unconfirmed close'} of the same Journal`, async t => {
    const f = await fixture();
    const path = join(f.scratch.path, 'state', 'client.sqlite3');
    const close = DatabaseSync.prototype.close;
    const cause = new Error('OriginalJournalClosePending');
    let permitted = false;
    const attempts: DatabaseSync[] = [];
    const fault = t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
      if (this.isOpen && this.location('main') === path) {
        attempts.push(this);
        if (!permitted) {
          if (closeFailure === 'error') throw cause;
          return false as unknown as void;
        }
      }
      return close.call(this);
    });
    const selected = prepareCombinedWorkspacePublication(f.configuration);
    try {
      const publisher = await selected.openPublisher();
      const closePending = () => closeFailure === 'error'
        ? assert.rejects(selected.journal.close(), error => error === cause)
        : assert.rejects(selected.journal.close());
      await closePending();
      assert.equal(attempts.length, 1);
      assert.equal(attempts[0].isOpen, true);
      assertStoreOwnerHeld(f.directory);
      assert.equal((await closePreparedLocalPublicationStoreOwnership(publisher.owner)).pending, true);
      await closePending();
      assert.equal(attempts.length, 2);
      assert.strictEqual(attempts[1], attempts[0]);
      assert.equal(attempts[0].isOpen, true);
      assertStoreOwnerHeld(f.directory);
      permitted = true;
      assert.equal((await selected.journal.close()).pending, false);
      assert.equal(attempts.length, 3);
      assert.strictEqual(attempts[2], attempts[0]);
      assert.equal(attempts[0].isOpen, false);
      assert.equal((await closePreparedLocalPublicationStoreOwnership(publisher.owner)).pending, false);
      assertStoreOwnerAvailable(f.directory);
      assert.equal((await selected.journal.close()).pending, false);
      assert.equal(attempts.length, 3);
    } finally {
      permitted = true;
      fault.mock.restore();
      await selected.journal.close();
    }
    f.scratch.passed();
  });
}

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
  const original = await prepared(f.directory, dependency);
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

test('fresh Publisher exclusion remains nominal and rejects a competing original', async () => {
  const f = await fixture();
  const original = await prepared(f.directory);
  try {
    assertOriginalPreparedLocalPublicationStoreOwnership(original, f.directory);
    assert.throws(() => assertOriginalPreparedLocalPublicationStoreOwnership({...original}, f.directory),
      {code: 'PublicationStoreOwnershipLost'});
    assert.throws(() => beginPreparedStoreAdoption(Object.freeze({})),
      {code: 'PublicationStoreOwnershipLost'});
    await assert.rejects(prepared(f.directory), {code: 'PublicationStoreBusy'});
    const names = await readdir(f.directory);
    assert(names.length > 0 && names.every(isNodeStoreOwnerArtifact));
  } finally {
    assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
  }
  assertStoreOwnerAvailable(f.directory);
  f.scratch.passed();
});

test('the combined Publisher can adopt its original owner only once', async t => {
  const f = await fixture();
  const selected = prepareCombinedWorkspacePublication(f.configuration);
  t.after(() => selected.journal.close());
  const {openPublisher} = await selected.journal.openCanonicalValuesInstallation(
    {...f.configuration, directory: f.directory},
    {profile: 'standard', moon: moon as unknown as Parameters<typeof selected.journal.openCanonicalValuesInstallation>[1]['moon'],
      principal: 'ordinary-test', observedAt: '2026-10-13T00:00:00.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
  const publisher = await openPublisher();
  const {owner} = publisher;
  const receipt = captureOriginalLocalExecutionOwner(owner);
  assert.strictEqual(await openPublisher(), publisher);
  assert.deepEqual(captureOriginalLocalExecutionOwner(owner), receipt);
  assert.throws(() => beginPreparedStoreAdoption(owner), {code: 'PublicationStoreOwnershipLost'});
  assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, true);
  assertStoreOwnerHeld(f.directory);
  assert.equal((await selected.journal.close()).pending, false);
  assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, false);
  assert.throws(() => beginPreparedStoreAdoption(owner), {code: 'PublicationStoreOwnershipLost'});
  assertStoreOwnerAvailable(f.directory);
  f.scratch.passed();
});

test('cold Publisher preserves the original Store binding and refuses a foreign authority', async t => {
  const f = await fixture();
  const first = prepareCombinedWorkspacePublication(f.configuration);
  t.after(() => first.journal.close());
  const authority = (await first.openPublisher()).authorityInScope();
  assert.equal((await first.journal.close()).pending, false);
  const binding = join(f.scratch.path, 'source', 'store.json');
  const original = await readFile(binding, 'utf8');
  const database = join(f.scratch.path, 'state', 'client.sqlite3');
  const savedJournal = await readFile(database);
  const saved = JSON.parse(original);
  assert.equal(saved.root, join(f.scratch.path, 'source', 'results'));
  const foreign = JSON.stringify({...saved, root: join(f.scratch.path, 'elsewhere')});
  await writeFile(binding, foreign);
  const refused = prepareCombinedWorkspacePublication(f.configuration);
  t.after(() => refused.journal.close());
  await assert.rejects(refused.openPublisher(), error => {
    const failure = error as {code?: string; primaryFailure?: {code?: string}};
    return isCanonicalJournalOpenFailure(error) &&
      failure.code === 'InstalledHostJournalCleanupPending' &&
      failure.primaryFailure?.code === 'MoonBitHostFailure';
  });
  assert.equal(await readFile(binding, 'utf8'), foreign);
  assert.equal((await refused.journal.close()).pending, false);
  assert.deepEqual(await readFile(database), savedJournal);
  await writeFile(binding, original);
  const cold = prepareCombinedWorkspacePublication(f.configuration);
  t.after(() => cold.journal.close());
  assert.equal((await cold.openPublisher()).authorityInScope(), authority);
  assert.equal((await cold.journal.close()).pending, false);
  assert.equal(await readFile(binding, 'utf8'), original);
  f.scratch.passed();
});

test('retained material in a fresh publication prefix cannot start a combined Journal', async t => {
  for (const name of ['owner', 'unclassified']) {
    await t.test(name, async () => {
      const f = await fixture();
      await mkdir(f.directory);
      const path = join(f.directory, name);
      const wire = 'foreign original';
      if (name === 'owner') {
        await mkdir(path);
        await writeFile(join(path, 'owner.json'), wire);
      } else await writeFile(path, wire);
      const journal = prepareOrdinaryHostJournal({host: {}, installation: {root: f.scratch.path}, generation: {}});
      try {
        const code = name === 'owner' ? 'LegacyPublicationStoreFormat' : 'LocalAccountJournalOriginalUnavailable';
        await assert.rejects(journal.prepareCanonicalRoot(), {code});
        await assert.rejects(readdir(join(f.scratch.path, 'state')), {code: 'ENOENT'});
        assert.equal(await readFile(name === 'owner' ? join(path, 'owner.json') : path, 'utf8'), wire);
      } finally {assert.equal((await journal.close()).pending, false);}
      assertStoreOwnerAvailable(f.directory);
      f.scratch.passed();
    });
  }
});

test('an exchanged Publisher root invalidates its original and does not release the successor', async () => {
  const f = await fixture();
  const original = await prepared(f.directory);
  const first = captureOriginalLocalExecutionOwner(original);
  const parked = join(f.scratch.path, 'original-publication');
  let successor: Awaited<ReturnType<typeof prepared>> | undefined;
  try {
    await rename(f.directory, parked);
    successor = await prepared(f.directory);
    const later = captureOriginalLocalExecutionOwner(successor);
    assert.notEqual(later.identity, first.identity);
    assert.throws(() => captureOriginalLocalExecutionOwner(original), {code: 'PublicationStoreLeaseChanged'});
    assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
    assert.deepEqual(captureOriginalLocalExecutionOwner(successor), later);
    assertStoreOwnerHeld(f.directory);
  } finally {
    assert.equal((await closePreparedLocalPublicationStoreOwnership(original)).pending, false);
    if (successor !== undefined) {
      assert.equal((await closePreparedLocalPublicationStoreOwnership(successor)).pending, false);
    }
  }
  f.scratch.passed();
});
