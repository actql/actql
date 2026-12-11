import assert from 'node:assert/strict';
import {readdirSync} from 'node:fs';
import {basename} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {MockTracker} from 'node:test';
import {openNodeStoreOwnerLease, isNodeStoreOwnerArtifact} from '../../host-common/sqlite-transaction.mjs';

export function observeStoreOwnerAcquisitions(mock: MockTracker) {
  const acquired: DatabaseSync[] = [];
  const exec = DatabaseSync.prototype.exec;
  mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = Reflect.apply(exec, this, [sql]);
    if (sql === 'COMMIT' && isNodeStoreOwnerArtifact(basename(this.location() ?? ''))) {
      acquired.push(this);
    }
    return result;
  });
  return acquired;
}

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
