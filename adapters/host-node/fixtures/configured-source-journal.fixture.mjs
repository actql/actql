import assert from 'node:assert/strict';
import {realpathSync} from 'node:fs';
import {basename, join, relative, sep} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';

const obsolete = new Set(['client-requests.sqlite3', 'checkpoint-journal.sqlite3',
  'effect-ledger.sqlite3', 'delivery-attempts.sqlite3']);

export function observeConfiguredSourceJournal(t, expectedJournal) {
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
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const combined = join(stateDirectory, journalDatabaseFile);
    if (expectedJournal === 'combined') {
      assert.deepEqual(paths.filter(path => obsolete.has(basename(path))), [],
        'Single-Source Host leaves the old Journals unopened');
      assert.deepEqual(paths.filter(path => basename(path) === journalDatabaseFile), [combined]);
    } else {
      assert.equal(expectedJournal, 'legacy');
      assert.ok(paths.includes(join('requests', 'client-requests.sqlite3')),
        'Multi-Source Host uses the original request Journal');
      assert.ok(!paths.includes(combined), 'Multi-Source Host does not open the combined Journal');
    }
  };
}
