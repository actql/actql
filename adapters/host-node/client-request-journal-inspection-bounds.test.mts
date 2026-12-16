import assert from 'node:assert/strict';
import {mkdir, readdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {journalDirectoryEntries, snapshotJournalConfiguration} from './client-request-journal-format.mjs';
import {openCombinedSqliteTestJournal} from './fixtures/combined-sqlite-journal.fixture.mjs';
import {inspectSqliteSnapshot} from '../host-common/sqlite-format-inspection.mjs';
import {connectEmbeddedLocal} from './embedded-local.mjs';

type PendingStatus = Readonly<{pending: boolean}>;
type InspectionCleanup = Readonly<{status(): PendingStatus; retry(): PendingStatus}>;

function originalInspectionCleanup(failure: unknown): InspectionCleanup {
  assert(failure instanceof Error && 'code' in failure && 'cleanupPending' in failure &&
    'cleanupHandle' in failure);
  assert.equal(failure.code, 'ClientRequestJournalInspectionCleanupPending');
  assert.equal(failure.cleanupPending, true);
  const handle = failure.cleanupHandle;
  assert(handle && typeof handle === 'object' && 'status' in handle && 'retry' in handle &&
    typeof handle.status === 'function' && typeof handle.retry === 'function');
  return handle as InspectionCleanup;
}

const root=fileURLToPath(new URL('../../_build/',import.meta.url));
async function fixture(){
  const scratch=await createOwnedScratch({parent:root,prefix:'journal-directory-bound-',
    label:'original bounded journal inspection'});
  const directory = join(scratch.path, 'state');
  await mkdir(directory);
  const file = join(directory, 'client.sqlite3');
  return {directory, file, scratch};
}

const policy = {maxDatabaseBytes: 1024 * 1024,
  primarySqlLimits: {maxPreparedStatements: 256, maxSqlBytes: 8192, maxTotalSqlBytes: 262144},
  primaryExecutionLimits: {maxParameters: 32, maxParameterBytes: 262144, maxResultRows: 128},
  maxWalFrames: 200000};

test('directory acquisition refuses during the bounded scan without reclassifying current bytes as corruption', async () => {
  const {directory, file, scratch} = await fixture();
  openCombinedSqliteTestJournal(file, policy).close();
  await writeFile(join(directory, 'retained-unrelated-original'), 'preserve-original');
  const before = await readdir(directory);
  const database = await readFile(file);
  assert.throws(() => journalDirectoryEntries(directory, 1, undefined), {code: 'ClientRequestJournalInspectionUnavailable'});
  assert.deepEqual(await readdir(directory), before);
  assert.deepEqual(await readFile(file), database);
  scratch.passed();
});

test('an exact directory ceiling preserves full-name currentness and unknown retained entries', async () => {
  const {directory, file, scratch} = await fixture();
  openCombinedSqliteTestJournal(file, policy).close();
  await writeFile(join(directory, 'retained-unrelated-original'), 'preserve-original');
  const entries = await readdir(directory);
  assert.deepEqual(journalDirectoryEntries(directory, entries.length, undefined), entries.sort());
  assert.equal(await readFile(join(directory, 'retained-unrelated-original'), 'utf8'), 'preserve-original');
  await writeFile(join(directory, 'one-more-original'), 'also-preserve');
  assert.throws(() => journalDirectoryEntries(directory, entries.length, undefined), {code: 'ClientRequestJournalInspectionUnavailable'});
  assert.equal(await readFile(join(directory, 'one-more-original'), 'utf8'), 'also-preserve');
  scratch.passed();
});

test('invalid inspection-work ceilings refuse before creating a journal', async () => {
  const {directory, file, scratch} = await fixture();
  for (const maxInspectionEntries of [0, -1, NaN, Infinity, 1.5]) {
    assert.throws(() => openCombinedSqliteTestJournal(file, {...policy, maxInspectionEntries}),
      {code: 'InvalidClientRequestJournalConfiguration'});
  }
  assert.deepEqual(await readdir(directory), []);
  scratch.passed();
});

test('an ordinary directory scan reads one lookahead and retains UTF-16 lexical name order', async () => {
  const {directory, scratch} = await fixture();
  const names = ['b', String.fromCodePoint(0xe000), String.fromCodePoint(0x10000), 'aa'];
  for (const name of names) await writeFile(join(directory, name), '');
  const originalOpen = fs.opendirSync;
  let reads = 0, closes = 0;
  fs.opendirSync = function (path, options) {
    const original = Reflect.apply(originalOpen, fs, [path, options]) as fs.Dir;
    const read = original.readSync, close = original.closeSync;
    original.readSync = function () {
      reads++;
      return Reflect.apply(read, this, []);
    };
    original.closeSync = function () {
      closes++;
      return Reflect.apply(close, this, []);
    };
    return original;
  };
  syncBuiltinESMExports();
  try {
    assert.deepEqual(journalDirectoryEntries(directory, names.length, undefined), names.sort());
    assert.equal(reads, names.length + 1);
    assert.equal(closes, 1);
    reads = 0;
    assert.throws(() => journalDirectoryEntries(directory, names.length - 1, undefined),
      {code: 'ClientRequestJournalInspectionUnavailable'});
    assert.equal(reads, names.length);
    assert.equal(closes, 2);
  } finally {
    fs.opendirSync = originalOpen;
    syncBuiltinESMExports();
  }
  scratch.passed();
});

for(const mode of['false','throw'])test('real Dir '+mode+' close retains the same original callback and refuses handoff',async()=>{
  const {directory, file, scratch} = await fixture();
  openCombinedSqliteTestJournal(file, policy).close();
  const originalOpen=fs.opendirSync;
  let pending: InspectionCleanup | undefined;
  let allowClose=false,reads=0,closes=0;
  const cause=Object.freeze(new Error('OriginalDirectoryCloseRefusal'));
  fs.opendirSync=function(path: Parameters<typeof fs.opendirSync>[0],options?: fs.OpenDirOptions){
    assert.equal(path,directory);assert.deepEqual(options,{bufferSize:1});
    const original: fs.Dir = Reflect.apply(originalOpen,fs,[path,options]);
    const read=original.readSync,close=original.closeSync;
    original.closeSync=function(this: fs.Dir){
      assert.equal(this,original);closes++;
      if(!allowClose){if(mode==='throw')throw cause;return false;}
      return Reflect.apply(close,original,[]);
    };
    original.readSync=function(this: fs.Dir){
      reads++;
      original.closeSync=()=>undefined;
      return Reflect.apply(read,original,[]);
    };
    return original;
  };
  syncBuiltinESMExports();
  try{
    assert.throws(() => journalDirectoryEntries(directory, 16, undefined), failure => {
      pending=originalInspectionCleanup(failure);return true;
    });
    assert(pending);
    assert.equal(pending.status().pending,true);assert.equal(closes,1);
    const capturedReads=reads;
    assert.equal(pending.retry().pending,true);assert.equal(closes,2);
    assert.equal(reads,capturedReads);
    allowClose=true;
    assert.equal(pending.retry().pending,false);assert.equal(closes,3);
    assert.equal(reads,capturedReads);
  }finally{
    fs.opendirSync=originalOpen;syncBuiltinESMExports();
    allowClose=true;if(pending?.status().pending)pending.retry();
  }
  assert(pending);
  assert.equal(pending.status().pending,false);
  scratch.passed();
});

test('a full-name snapshot still refuses a new unrelated entry added during SQLite inspection', async () => {
  const {directory, file, scratch} = await fixture();
  openCombinedSqliteTestJournal(file, policy).close();
  const entries = journalDirectoryEntries(directory, 32, undefined);
  const before = await readFile(file);
  const added = join(directory, 'concurrent-original');
  const originalWrite = fs.writeSync;
  let changed = false;
  fs.writeSync = function (...args: [number, ...unknown[]]) {
    const result = Reflect.apply(originalWrite, fs, args);
    if (!changed) {
      changed = true;
      fs.writeFileSync(added, 'preserve-new-original');
    }
    return result;
  };
  syncBuiltinESMExports();
  try {
    assert.throws(() => inspectSqliteSnapshot(file, database => database.prepare('PRAGMA application_id').get()?.application_id, {
      validateSource() {
        const observed = journalDirectoryEntries(directory, 32, undefined);
        return observed.length === entries.length && observed.every((name, index) => name === entries[index]);
      },
    }), {code: 'UnknownSqliteJournalFormat'});
    assert.equal(changed, true);
    assert.equal(await readFile(added, 'utf8'), 'preserve-new-original');
    assert.deepEqual(await readFile(file), before);
  } finally {fs.writeSync = originalWrite; syncBuiltinESMExports();}
  scratch.passed();
});

test('bounded inspection keeps unmarked and unknown format refusal separate from resource refusal', async () => {
  const {scratch} = await fixture();
  for (const [name, file, body, code] of [
    ['legacy', 'requests/client-requests.sqlite3', 'preserve-legacy-original', 'LegacyHostRootFormat'],
    ['unknown', 'unrecognized', 'preserve-unknown-original', 'LocalAccountJournalOriginalUnavailable'],
  ]) {
    const directory = join(scratch.path, name);
    await mkdir(join(directory, name === 'legacy' ? 'requests' : ''), {recursive: true});
    await writeFile(join(directory, file), body);
    await assert.rejects(connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}}),
      {code});
    assert.equal(await readFile(join(directory, file), 'utf8'), body);
  }
  scratch.passed();
});

test('retained journal copy extent is an inspection Unavailable, not corrupt or rewritten state', async () => {
  const {file, scratch} = await fixture();
  openCombinedSqliteTestJournal(file, policy).close();
  const before = await readFile(file);
  assert.throws(() => openCombinedSqliteTestJournal(file, {...policy, maxInspectionBytes: 1}, 'existing'),
    {code: 'ClientRequestJournalInspectionUnavailable'});
  assert.deepEqual(await readFile(file), before);
  const exact = openCombinedSqliteTestJournal(file, {...policy, maxInspectionBytes: before.length}, 'existing');
  exact.close();
  assert.deepEqual(await readFile(file), before);
  scratch.passed();
});
