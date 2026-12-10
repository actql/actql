import assert from 'node:assert/strict';
import {readdirSync} from 'node:fs';
import {openNodeStoreOwnerLease, isNodeStoreOwnerArtifact} from '../../host-common/sqlite-transaction.mjs';

export function assertStoreOwnerHeld(root: string) {
  assert.throws(() => {
    // Close even an unexpected successful acquisition before the test fails.
    openNodeStoreOwnerLease(root).close();
  }, {code: 'PublicationStoreBusy'});
}

export function assertStoreOwnerAvailable(root: string) {
  let names: string[];
  try { names = readdirSync(root); }
  catch (cause) { if ((cause as NodeJS.ErrnoException).code === 'ENOENT') return; throw cause; }
  if (names.some(isNodeStoreOwnerArtifact)) assert.equal(openNodeStoreOwnerLease(root).close(), true);
}
