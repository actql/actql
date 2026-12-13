import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import fs from 'node:fs';
import {nativeBindings} from './client-request-journal-facility-current.fixture.mjs';
import {spawnSync} from 'node:child_process';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {inspectSqliteSnapshot} from '../host-common/sqlite-format-inspection.mjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';
import {openCombinedSqliteTestJournal} from './fixtures/combined-sqlite-journal.fixture.mjs';

const {assertOriginalClientRequestJournalFacilityCurrent} = originalClientRequestJournalFacility;

const limits = Object.freeze({maxDatabaseBytes: 1048576, maxWalFrames: 200000,
  primarySqlLimits: {maxPreparedStatements: 256,
    maxSqlBytes: 8192, maxTotalSqlBytes: 262144},
  primaryExecutionLimits: {maxParameters: 32,
    maxParameterBytes: 262144, maxResultRows: 128}});
const mutationChild = fileURLToPath(new URL('./client-request-journal-facility-current.fixture.mjs', import.meta.url));

async function fixture() {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-facility-current-', label: 'same native Journal facility currentness',
  });
  return {scratch, directory: join(scratch.path, 'client.sqlite3')};
}

// Actual native SQLite and filesystem, with explicit currentness faults.
// Correspondence/currentness is not an operational Root or capacity issuer.
test('fixed Journal namespace accepts only the same native constructor pair', () => {
  assert.equal(assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync), undefined);
  for (const [database, statement] of [[{}, StatementSync], [DatabaseSync, {}],
    [Object.assign(function () {}, DatabaseSync), StatementSync]]) {
    assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(database, statement),
      {code: 'ClientRequestJournalFacilityUnavailable'});
  }
  assert.equal(assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync), undefined);
});

test('Journal namespace also checks the exact earlier filesystem and crypto operations', () => {
  const held = nativeBindings();
  assert.equal(assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync, held), undefined);
  for (const [group,name] of [['fs','opendirSync'],['crypto','randomBytes'],['constants','O_RDONLY']]) {
    const foreign = {...held,[group]:{...held[group],[name]:group==='constants'?42:()=>{}}};
    assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync, foreign),
      {code:'ClientRequestJournalFacilityUnavailable'});
  }
  assert.equal(assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync, held), undefined);
});

test('foreign filesystem receipt accessors and proxies are refused without evaluating them', () => {
  const held = nativeBindings();
  let reads = 0;
  const getters = {...held.fs};
  Object.defineProperty(getters,'openSync',{get(){reads++;return fs.openSync;}});
  assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync,
    {...held,fs:getters}), {code:'ClientRequestJournalFacilityUnavailable'});
  const proxy = new Proxy(held,{getOwnPropertyDescriptor(){reads++;throw new Error('MustNotReadProxy');}});
  assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync, proxy),
    {code:'ClientRequestJournalFacilityUnavailable'});
  assert.equal(reads,0);
});

test('same startup async filesystem originals cannot be replaced by an equal-shaped receipt', () => {
  const held = {...nativeBindings(), promises: {...fs.promises, open() {}}};
  assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(
    DatabaseSync, StatementSync, held), {code: 'ClientRequestJournalFacilityUnavailable'});
});

test('selected async filesystem replacement is rejected and restoration does not revive it', () => {
  const result = spawnSync(process.execPath, [mutationChild, 'promises'], {encoding: 'utf8', timeout: 15000});
  assert.equal(result.error,undefined);
  assert.equal(result.status,0,result.stderr);
});

for (const selected of ['crypto','directory','realpath']) {
  test(`selected ${selected} operation replacement remains refused after restoration`, () => {
    const result = spawnSync(process.execPath, [mutationChild, selected], {encoding: 'utf8', timeout: 15000});
    assert.equal(result.error,undefined);
    assert.equal(result.status,0,result.stderr);
  });
}

test('selected current refusal precedes the first Journal directory or database acquisition', async () => {
  const {scratch, directory} = await fixture();
  const original = new Error('OriginalJournalFacilityNotCurrent');
  assert.throws(() => openCombinedSqliteTestJournal(directory, {...limits,
    primaryCurrent() { throw original; }}), error => error === original);
  assert.equal(existsSync(directory), false);
  scratch.passed();
});

test('later current refusal prevents Journal use without disabling its original native close', async () => {
  const {scratch, directory} = await fixture();
  let current = true;
  const original = new Error('OriginalJournalFacilityChanged');
  const journal = openCombinedSqliteTestJournal(directory, {...limits, primaryCurrent() {
    if (!current) throw original;
    assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync);
  }});
  current = false;
  assert.throws(() => journal.observation.observationStorage(), error => error === original);
  assert.equal(journal.observation.observationAttempted, false);
  journal.close();
  assert.equal(journal.primary.physicalOriginal, undefined);
  scratch.passed();
});

test('same selected current and SQL execution bounds cover the separate observation connection', async () => {
  const {scratch, directory} = await fixture();
  let observations = 0;
  const journal = openCombinedSqliteTestJournal(directory, {...limits, primaryCurrent() {
    observations++;
    assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync);
  }});
  const before = observations;
  journal.observation.observationStorage();
  assert.ok(observations > before + 8);
  journal.close();
  assert.equal(journal.primary.physicalOriginal, undefined);
  assert.equal(journal.observation.observationAttempted, true);
  assert.equal(journal.observation.observationDatabaseClosed, true);
  scratch.passed();
});

for (const refusedAt of [3, 4]) {
  test(`cold inspection current refusal ${refusedAt === 3 ? 'before' : 'after'} native open retains and closes its original`, async () => {
    const {scratch} = await fixture();
    const path = join(scratch.path, 'source.sqlite3');
    const source = new DatabaseSync(path);
    source.exec('CREATE TABLE metadata(value TEXT) STRICT');
    source.close();
    let observations = 0, opens = 0;
    let wrapper: DatabaseSync | undefined;
    const original = new Error('OriginalColdJournalCurrentChanged');
    const open = DatabaseSync.prototype.open;
    DatabaseSync.prototype.open = function (this: DatabaseSync) {
      wrapper = this; opens++;
      return Reflect.apply(open, this, []);
    };
    try {
      assert.throws(() => inspectSqliteSnapshot(path, () => assert.fail('refused before inspection'), {
        maxSourceBytes: 1048576,
        assertCurrent() { if (++observations === refusedAt) throw original; },
      }), error => error === original);
      assert.equal(opens, refusedAt === 3 ? 0 : 1);
      if (wrapper !== undefined) assert.equal(wrapper.isOpen, false);
    } finally { DatabaseSync.prototype.open = open; }
    scratch.passed();
  });
}

test('replacing a selected native operation invalidates its original even after restoration', () => {
  const original = DatabaseSync.prototype.prepare;
  try {
    DatabaseSync.prototype.prepare = function () { throw new Error('MustNotUseReplacement'); };
    assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync),
      {code: 'ClientRequestJournalFacilityUnavailable'});
  } finally { DatabaseSync.prototype.prepare = original; }
  assert.throws(() => assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync),
    {code: 'ClientRequestJournalFacilityUnavailable'});
});
