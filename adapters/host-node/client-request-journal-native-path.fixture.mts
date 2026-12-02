import assert from 'node:assert/strict';
import fs from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

const selected = process.argv[2];
assert(selected === 'primary' || selected === 'copy');
const originalNative = fs.realpathSync.native;
let reads = 0;
fs.realpathSync.native = function (...args) {
  reads++;
  return Reflect.apply(originalNative, this, args);
};
const {openClientRequestJournal} = await import('./client-request-journal.mjs');
const {inspectSqliteSnapshot} = await import('../host-common/sqlite-format-inspection.mjs');

// The currentness check for production independently refuses this replacement.
fs.realpathSync.native = () => {throw new Error('MustNotCallReplacementNative');};
const scratch = await createOwnedScratch({
  parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
  prefix: 'journal-native-path-', label: 'same native canonical-path diagnostic',
});
let journal: ReturnType<typeof openClientRequestJournal> | undefined;
try {
  if (selected === 'primary') {
    journal = openClientRequestJournal(join(scratch.path, 'requests'), {primaryCurrent() {}});
    assert.equal(reads, 1);
  } else {
    const {DatabaseSync} = await import('node:sqlite');
    const path = join(scratch.path, 'original.sqlite3');
    const database = new DatabaseSync(path);
    database.exec("CREATE TABLE metadata(value TEXT) STRICT; INSERT INTO metadata VALUES ('original')");
    database.close();
    assert.equal(inspectSqliteSnapshot(path, db => db.prepare('SELECT value FROM metadata').get()?.value,
      {assertCurrent() {}}), 'original');
    assert.equal(reads, 2);
  }
} finally {
  fs.realpathSync.native = originalNative;
  journal?.close();
}
scratch.passed();
