import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';

// Observe the physical connection before the Host opens it. Audit statements
// use the unwrapped prepare and cannot add a database to the observation.
export function observeHostSqlite(t: Pick<TestContext, 'mock'>, matches: (path: string) => boolean,
    beforeClose?: (close: () => void) => void) {
  const paths = new Set<string>();
  const connections = new WeakSet<DatabaseSync>();
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    const path = this.location();
    if (path !== null && matches(path)) {
      paths.add(path);
      connections.add(this);
    }
    return statement;
  });
  const observedPath = () => {
    assert.equal(paths.size, 1, `Expected one Host SQLite database, found ${[...paths].join(', ') || 'none'}`);
    return [...paths][0];
  };
  if (beforeClose !== undefined) {
    const close = DatabaseSync.prototype.close;
    t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
      if (!connections.has(this)) return close.call(this);
      observedPath();
      return beforeClose(() => close.call(this));
    });
  }
  return <T,>(read: (prepare: DatabaseSync['prepare'], path: string) => T): T => {
    const path = observedPath();
    const database = new DatabaseSync(path, {readOnly: true});
    try {
      database.exec('BEGIN');
      return read(prepare.bind(database), path);
    } finally {
      database.close();
    }
  };
}
