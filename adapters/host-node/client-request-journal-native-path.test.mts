import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {mkdirSync, readFileSync, symlinkSync, realpathSync} from 'node:fs';
import {join} from 'node:path';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

// Fresh actual Node SQLite/FS children with a counted native forwarding port.
// This diagnostic establishes selection/capture, not an operational supplier.
for (const selected of ['primary', 'copy']) {
  test(`selected ${selected} canonical paths use the captured native operation`, () => {
    const child = fileURLToPath(new URL('./client-request-journal-native-path.fixture.mjs', import.meta.url));
    const result = spawnSync(process.execPath, [child, selected], {encoding: 'utf8', timeout: 15000});
    assert.equal(result.error,undefined);
    assert.equal(result.status,0,result.stderr);
  });
}

function fileURLToPathForBuild() {
  return fileURLToPath(new URL('../../_build/', import.meta.url));
}

test('selected native paths retain the real ancestor-link Journal and cold-copy meaning', async () => {
  const {openClientRequestJournal,observeOriginalClientRequestJournalCustody} =
    await import('./client-request-journal.mjs');
  const {inspectSqliteSnapshot} = await import('../host-common/sqlite-format-inspection.mjs');
  const scratch=await createOwnedScratch({parent:fileURLToPathForBuild(),
    prefix:'journal-native-link-',label:'same original linked Journal path diagnostic'});
  const target=join(scratch.path,'target'),alias=join(scratch.path,'alias');
  mkdirSync(target);
  symlinkSync(target,alias,'dir');
  const directory=join(alias,'requests');
  let journal=openClientRequestJournal(directory,{primaryCurrent(){}});
  journal.close();
  assert.equal(observeOriginalClientRequestJournalCustody(journal).databaseClosed,true);
  const path=join(directory,'client-requests.sqlite3');
  assert.equal(realpathSync(path),join(realpathSync(target),'requests','client-requests.sqlite3'));
  const before=readFileSync(path);
  const count = inspectSqliteSnapshot(path, db =>
    db.prepare('SELECT count(*) AS n FROM sqlite_master').get()?.n, {assertCurrent() {}});
  assert(typeof count === 'number' && count > 0);
  assert.deepEqual(readFileSync(path),before);
  journal=openClientRequestJournal(directory,{primaryCurrent(){}});
  journal.close();
  assert.equal(observeOriginalClientRequestJournalCustody(journal).databaseClosed,true);
  scratch.passed();
});
