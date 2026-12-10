import assert from 'node:assert/strict';
import {realpathSync} from 'node:fs';
import {basename, join, relative, sep} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';

const obsolete = new Set(['client-requests.sqlite3', 'checkpoint-journal.sqlite3',
  'effect-ledger.sqlite3', 'delivery-attempts.sqlite3']);

export function observeConfiguredSourceJournal(t) {
  const touched = new Set();
  for (const method of ['prepare', 'exec']) {
    const original = DatabaseSync.prototype[method];
    t.mock.method(DatabaseSync.prototype, method, function(...args) {
      const path = this.location();
      if (typeof path === 'string') touched.add(path);
      return Reflect.apply(original, this, args);
    });
  }
  return root => {
    const directory = realpathSync(root) + sep;
    const paths = [...touched].filter(path => path.startsWith(directory))
      .map(path => relative(directory, path)).sort();
    assert.deepEqual(paths.filter(path => obsolete.has(basename(path))), [],
      'Configured Source must leave the old Journals unopened');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const expected = join(stateDirectory, journalDatabaseFile);
    assert.deepEqual(paths.filter(path => basename(path) === journalDatabaseFile), [expected]);
    return join(directory, expected);
  };
}
