import assert from 'node:assert/strict';
import {lstat, realpath} from 'node:fs/promises';
import {basename, dirname, join, resolve} from 'node:path';
import {registerSqliteOpenRecorder, sqliteOpens} from '../../../host-node/fixtures/sqlite-open-record.fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

export async function observeGithubSourcePublication<T>(
  directory: string, credentialDirectory: string, publish: () => Promise<T>,
): Promise<T> {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  await assert.rejects(lstat(journal), {code: 'ENOENT'});
  const recorder = registerSqliteOpenRecorder();
  const before = sqliteOpens.length;
  try {
    const publication = await publish();
    // The independent credential store witnesses that this SDK used the recorder.
    const credentialRoots = new Set([resolve(credentialDirectory), await realpath(credentialDirectory)]);
    assert.ok(sqliteOpens.slice(before).some(path => credentialRoots.has(dirname(resolve(path)))),
      'The credential Journal must be visible to the SQLite recorder');
    return publication;
  } finally {
    recorder.deregister();
    assert.deepEqual(sqliteOpens.slice(before).filter(path => basename(path) === journalDatabaseFile &&
      basename(dirname(path)) === stateDirectory), [], 'Source publication must not open the Run Journal');
    await assert.rejects(lstat(journal), {code: 'ENOENT'});
  }
}
