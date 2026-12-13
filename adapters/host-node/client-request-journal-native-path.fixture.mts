import assert from 'node:assert/strict';
import fs from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

const selected = process.argv[2];
assert(selected === 'primary' || selected === 'copy');
const originalNative = fs.realpathSync.native;
let reads = 0;
let selectedDirectory: string | undefined;
fs.realpathSync.native = function (...args) {
  if (selectedDirectory === undefined || args[0] === selectedDirectory) {
    assert.equal(this, fs.realpathSync);
    reads++;
  }
  return Reflect.apply(originalNative, this, args);
};
const {inspectSqliteSnapshot} = await import('../host-common/sqlite-format-inspection.mjs');

const scratch = await createOwnedScratch({
  parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
  prefix: 'journal-native-path-', label: 'same native canonical-path diagnostic',
});
try {
  if (selected === 'primary') {
    const directory = join(scratch.path, 'host');
    selectedDirectory = join(directory, 'state');
    reads = 0;
    const {connectEmbeddedLocal} = await import('./embedded-local.mjs');
    const client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
    try { assert.equal(reads, 1); }
    finally { await client.close(); }
  } else {
    // The bounded inspection keeps the selected call and never calls its replacement.
    fs.realpathSync.native = () => {throw new Error('MustNotCallReplacementNative');};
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
}
scratch.passed();
