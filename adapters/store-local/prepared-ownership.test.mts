import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import assert from 'node:assert/strict';
import {readdir, rename} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership, beginPreparedStoreAdoption,
  captureOriginalLocalExecutionOwner, closePreparedLocalPublicationStoreOwnership,
  prepareCanonicalLocalPublicationOwnership} from './prepared-publication-store-ownership.mjs';

const bounds = Object.freeze({maxWireBytes: 16384, maxDirectoryEntries: 64});

async function fixture() {
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: 'prepared-store-owner-', label: 'prepared Publisher ownership'});
  return {scratch, directory: join(scratch.path, 'publication')};
}

const prepared = (directory: string, dependency?: Readonly<{status(): unknown}>) =>
  prepareCanonicalLocalPublicationOwnership(directory, bounds, dependency);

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
