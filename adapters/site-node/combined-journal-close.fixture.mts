import assert from 'node:assert/strict';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';

export function failFirstCombinedJournalClose(directory: string, mock: TestContext['mock']) {
  const path = join(directory, 'state', 'client.sqlite3');
  const original = DatabaseSync.prototype.close;
  let armed = false;
  let failedOwner: DatabaseSync | undefined;
  let closed = false;
  mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync) {
    if (this === failedOwner) {
      assert.equal(closed, false);
      const result = original.call(this);
      assert.equal(this.isOpen, false);
      closed = true;
      return result;
    }
    if (armed && failedOwner === undefined && this.isOpen && this.location() === path) {
      failedOwner = this;
      throw new Error('InjectedCombinedJournalCloseFailure');
    }
    return original.call(this);
  });
  return {
    arm() { armed = true; },
    assertPending() {
      assert.ok(failedOwner, 'the combined Journal close received the injected fault');
      assert.equal(failedOwner.isOpen, true);
      assert.equal(closed, false);
    },
    assertClosed() {
      assert.equal(closed, true, 'retry closed the same combined Journal connection');
    },
  };
}
