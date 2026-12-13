import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdirSync, readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import recipeModule from './host-journal-service-recipe.cjs';
import nativeImage from './host-journal-native-image.cjs';
import {createHostJournalDirectoryInspector} from './host-journal-directory.mjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';
import {openCombinedSqliteTestJournal} from './fixtures/combined-sqlite-journal.fixture.mjs';

const {assertOriginalClientRequestJournalFacilityCurrent} = originalClientRequestJournalFacility;

const shared = Object.freeze({explicitUnaccountedControlFixture: true});
const recipe = recipeModule.declareHostJournalServiceRecipe(shared);
const temporaryDirectory = tmpdir();
const error = {code: 'HostJournalServiceArgumentsUnavailable'};
const noCurrent = () => {};

test('fixed Journal selection retains the Host evidence limits and refuses caller limits', () => {
  const control = Object.freeze({explicitControlAlias: true});
  const debugEvidenceLimits = Object.freeze({maxWireBytes: 512, maxNodes: 16, maxDepth: 4});
  const directory = () => {};
  const options = {updateOriginalControl: control as object, debugEvidenceLimits,
    submissionEpochNow: undefined, submissionEpochTtlMs: undefined};
  const selected = recipe.selectArguments(options, directory, temporaryDirectory, noCurrent);
  assert.strictEqual(selected.updateOriginalControl, control);
  assert.strictEqual(selected.debugEvidenceLimits, debugEvidenceLimits);
  assert.strictEqual(selected.primaryCurrent, noCurrent);
  assert.strictEqual(selected.primaryDirectoryInspection, directory);
  assert.strictEqual(selected.primarySqlLimits, recipe.journal.primarySqlLimits);
  assert.equal(selected.inspectionTemporaryDirectory, temporaryDirectory);
  assert.equal(Object.getPrototypeOf(selected), null);
  assert.ok(Object.isFrozen(selected));
  options.updateOriginalControl = {};
  assert.strictEqual(selected.updateOriginalControl, control);
  assert.throws(() => recipe.selectArguments({...options, maxDatabaseBytes: 1},
    directory, temporaryDirectory, noCurrent), error);
  assert.strictEqual(recipe.sharedControl, shared);
  assert.equal(recipe.numericalBackingClaim, false);
  assert.equal(recipe.allocationSuccessGuaranteed, false);
});

test('selected Journal arguments refuse accessors, proxies and clock closures without calling them', () => {
  let observed = 0;
  for (const options of [
    {get updateOriginalControl() { observed++; return undefined; }},
    {get debugEvidenceLimits() { observed++; return undefined; }},
    {get submissionEpochNow() { observed++; return undefined; }},
    {submissionEpochNow() { observed++; }},
    new Proxy({}, {ownKeys() { observed++; return []; }}),
  ]) {
    assert.throws(() => recipe.selectArguments(options, () => {}, temporaryDirectory, noCurrent), error);
  }
  assert.equal(observed, 0);
  assert.throws(() => recipe.selectArguments({}, () => {}, 'relative', noCurrent), error);
  const original = new Error('same original current refusal');
  assert.throws(() => recipe.selectArguments({}, () => {}, temporaryDirectory,
    () => { throw original; }), value => value === original);
});

test('current callbacks cannot replace fixed argument construction or unknown-name refusal', () => {
  const originalCreate = Object.create, originalAssign = Object.assign;
  const originalIncludes = Array.prototype.includes;
  let entered = 0;
  const poison = () => {
    Object.create = () => { entered++; throw new Error('ReplacedCreate'); };
    Object.assign = () => { entered++; throw new Error('ReplacedAssign'); };
    Array.prototype.includes = () => true;
  };
  let selected: ReturnType<typeof recipe.selectArguments>, failure: unknown;
  try {
    selected = recipe.selectArguments({}, () => {}, temporaryDirectory, poison);
    try { recipe.selectArguments({maxDatabaseBytes: 1}, () => {}, temporaryDirectory, poison); }
    catch (cause) { failure = cause; }
  } finally {
    Object.create = originalCreate;
    Object.assign = originalAssign;
    Array.prototype.includes = originalIncludes;
  }
  assert.equal(entered, 0);
  assert.equal(Object.getPrototypeOf(selected), null);
  assert.strictEqual(selected.primarySqlLimits, recipe.journal.primarySqlLimits);
  assert.equal((failure as NodeJS.ErrnoException | undefined)?.code, error.code);
});

// Real retained Darwin directory module and SQLite/FS. The selected recipe and
// Host/control below remain explicit unaccounted fixtures, not a production
// operational issuer, full namespace or normal installed N0 qualification.
const packageRoot = process.env.ACTQL_DIRECTORY_NATIVE_DIAGNOSTIC_ROOT;
function selectedArguments(current: Parameters<typeof createHostJournalDirectoryInspector>[2]) {
  assert.equal(typeof packageRoot, 'string', 'the matching retained native package is required');
  const fact = JSON.parse(readFileSync(join(packageRoot!,
    '_build/native/directory-original.json'), 'utf8')).binary as unknown;
  const limits = Object.freeze({...recipe.directoryLimits, temporaryDirectory});
  const image = nativeImage.loadHostJournalDirectoryNative(packageRoot, fact, limits, noCurrent);
  const inspection = createHostJournalDirectoryInspector(image.operations, limits, current);
  const {submissionEpochTtlMs, submissionEpochNow, ...selected} =
    recipe.selectArguments({}, inspection, temporaryDirectory, current);
  assert.equal(submissionEpochTtlMs, undefined);
  assert.equal(submissionEpochNow, undefined);
  return selected;
}
async function fixture(label: string) {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-selected-service-', label,
  });
  const directory = join(scratch.path, 'state');
  mkdirSync(directory);
  return {scratch, path: join(directory, 'client.sqlite3')};
}

test('fixed service arguments construct both actual Journal connections and inspect their same saved bytes', async () => {
  const {scratch, path} = await fixture('fixed Journal recipe actual constructor and cold inspection');
  let fences = 0;
  const current = () => {
    fences++;
    assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync);
  };
  const selected = selectedArguments(current);
  const first = openCombinedSqliteTestJournal(path, selected);
  first.observation.observationStorage();
  first.close();
  assert.equal(first.primary.physicalOriginal, undefined);
  assert.equal(first.observation.observationDatabaseClosed, true);
  const second = openCombinedSqliteTestJournal(path, selected, 'existing');
  second.observation.observationStorage();
  second.close();
  assert.equal(second.primary.physicalOriginal, undefined);
  assert.equal(second.observation.observationDatabaseClosed, true);
  assert.ok(fences > 1);
  scratch.passed();
});

test('same fixed current reaches native operations while original Journal close remains reachable', async () => {
  const {scratch, path} = await fixture('fixed Journal recipe same current and physical close');
  let changed = false;
  const original = new Error('same selected facility changed');
  const current = () => {
    if (changed) throw original;
    assertOriginalClientRequestJournalFacilityCurrent(DatabaseSync, StatementSync);
  };
  const selected = selectedArguments(current);
  const journal = openCombinedSqliteTestJournal(path, selected);
  changed = true;
  assert.throws(() => journal.observation.observationStorage(), value => value === original);
  journal.close();
  assert.equal(journal.primary.physicalOriginal, undefined);
  assert.equal(journal.observation.observationAttempted, false);
  scratch.passed();
});
