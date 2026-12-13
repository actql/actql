import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {mkdtemp, mkdir, readFile, rm, writeFile, access} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {localSqliteCombinedFormat} from '../adapters/store-local/local-sqlite-format.generated.mjs';
import {projectFileStoreProgressObservation} from './fixtures/project-file-store-progress-observation.mjs';

async function fixture(t: TestContext, size = 101) {
  const root = await mkdtemp(join(tmpdir(), 'actql-file-progress-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const state = join(root, 'state'); await mkdir(state);
  const path = join(state, 'client.sqlite3');
  const database = new DatabaseSync(path);
  try { for (const entry of localSqliteCombinedFormat.catalog) database.exec(entry.ddl); }
  finally { database.close(); }
  const destinationRoot = join(root, 'destination'); await mkdir(destinationRoot);
  const expectedFiles = Array.from({length: size}, (_, i) => ({path: `file-${i}`}));
  return {root, path, destinationRoot, expectedFiles,
    observe: (instrumented: boolean) => projectFileStoreProgressObservation({stateDir: root,
      destinationRoot, expectedFiles, instrumented})};
}

// Independent raw DB fixtures over the real physical schema. The counted
// records are not admitted claims, receipts, write ACKs or business success.
function records(path: string, from: number, to: number, outcome = false) {
  const db = new DatabaseSync(path);
  try {
    const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?)');
    for (let i = from; i < to; i++) {
      insert.run('client_effect_response_meta', `dispatch-${i}`, Buffer.from('private-response-body'));
      insert.run('client_effect_response_bytes', `reply-${i}`, Buffer.from('private-response-body'));
    }
    if (outcome) insert.run('client_effect_row_receipt', 'receipt-0', Buffer.from('private-outcome-wire'));
  } finally {db.close();}
}

test('failure progress reads only counts from the actual Ledger and bounded physical directory', async t => {
  const f = await fixture(t, 2); records(f.path, 0, 2, true);
  await writeFile(join(f.destinationRoot, 'file-0'), 'private-file-body');
  await writeFile(join(f.destinationRoot, '.temporary'), 'partial');
  await mkdir(join(f.destinationRoot, 'directory'));
  const before = await readFile(f.path), observation = f.observe(false);
  await observation.failure();
  assert.deepEqual(observation.data.failure!.ledger,
    {available: true, durableResponses: 2, recordedOutcomes: 1});
  assert.deepEqual(observation.data.failure!.files,
    {available: true, complete: true, entries: 3, regularFiles: 2, expectedFilesPresent: 1});
  assert.deepEqual(await readFile(f.path), before, 'read-only diagnostics preserve actual DB bytes');
  const wire = JSON.stringify(observation.data);
  for (const secret of ['private-response-body', 'private-outcome-wire', 'private-file-body', f.root])
    assert.equal(wire.includes(secret), false);
  assert.match(observation.data.qualification, /not physical write acknowledgements/u);
});

test('default observations perform no progress polling and do not create a missing Ledger', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-file-progress-missing-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const observation = projectFileStoreProgressObservation({stateDir: root,
    destinationRoot: join(root, 'absent'), expectedFiles: [{path: 'one'}]});
  observation.poll();
  assert.deepEqual(observation.data.milestones, []); assert.deepEqual(observation.data.errors, []);
  await observation.failure();
  assert.deepEqual(observation.data.failure!.ledger, {available: false});
  assert.deepEqual(observation.data.failure!.files, {available: false});
  await assert.rejects(access(join(root, 'state')), {code: 'ENOENT'});
});

test('instrumented existing-poll samples retain at most first per-ten and final observations', async t => {
  const f = await fixture(t), observation = f.observe(true);
  let previous = 0;
  for (const count of [0, 1, 9, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 101]) {
    records(f.path, previous, count); previous = count; observation.poll();
  }
  for (let i = 0; i < 5; i++) observation.poll();
  assert.equal(observation.data.milestones.length, 12);
  assert.deepEqual(observation.data.milestones.map(value => value.durableResponses),
    [1, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 101]);
  assert(observation.data.milestones.every(value => value.recordedOutcomes === 0));
  assert.equal(observation.data.instrumentedProgress, true);
  assert.match(observation.data.performanceQualification, /not formal performance/u);
});

test('diagnostic directory traversal stops at its bounded prefix', async t => {
  const f = await fixture(t, 1), observation = f.observe(false);
  for (let i = 0; i < 6; i++) await writeFile(join(f.destinationRoot, `extra-${i}`), '');
  await observation.failure();
  assert.equal((observation.data.failure!.files as {complete: boolean}).complete, false);
  assert.equal((observation.data.failure!.files as {entries: number}).entries, 3);
  assert.equal((observation.data.failure!.files as {expectedFilesPresent: number}).expectedFilesPresent, 0);
});

test('unexpected extra Ledger rows are unavailable rather than truncated progress', async t => {
  const f = await fixture(t, 1), observation = f.observe(true);
  records(f.path, 0, 5);
  observation.poll();
  assert.deepEqual(observation.data.milestones, []);
  await observation.failure();
  assert.deepEqual(observation.data.failure!.ledger, {available: false});
  assert(observation.data.errors.some(value => value.operation === 'ledger-count'));
});

test('schema refusal remains best effort and never replaces the original AbortError report', async t => {
  const f = await fixture(t), db = new DatabaseSync(f.path);
  db.exec('DROP TABLE actql_records'); db.close();
  const observation = f.observe(false), signal = AbortSignal.timeout(1);
  observation.stamp('window-start');
  let primary!: Error;
  try {await delay(20, undefined, {signal});}
  catch (error) {primary = error as Error; observation.stamp('terminal-or-abort'); await observation.failure();}
  observation.stamp('close-pending');
  const pending = JSON.parse(JSON.stringify({primary: {name: primary.name}, phaseTiming: observation.data}));
  assert.strictEqual(primary.cause, signal.reason); assert.equal(pending.primary.name, 'AbortError');
  assert.deepEqual(pending.phaseTiming.failure.ledger, {available: false});
  assert(pending.phaseTiming.stages.some((value: {stage: string}) => value.stage === 'terminal-or-abort'));
  observation.stamp('close-begin'); observation.stamp('close-end');
  for (const value of observation.data.stages) for (const field of ['wallMs', 'userCpuUs', 'systemCpuUs'] as const)
    assert(Number.isFinite(value[field]) && value[field] >= 0);
  assert.deepEqual(observation.data.stages.slice(-2).map(value => value.stage), ['close-begin', 'close-end']);
  assert(observation.data.errors.length > 0);
});
