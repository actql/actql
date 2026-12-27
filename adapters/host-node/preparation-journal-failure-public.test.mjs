import test, {before} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import fs, {mkdtemp, readdir, realpath, rm, stat} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {verifyLocalSourceRuntime,assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';
import {nodeTestArguments} from '../../scripts/test-execution.mjs';
import {assertPartialEffectSeedExit} from './fixtures/effect-crash-evidence.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
const storePath = root => join(root, stateDirectory, journalDatabaseFile);
let open,getSubmissionInput,coherence;
before(async()=>{
 const root = await realpath(fileURLToPath(new URL('../../', import.meta.url)));
 const parentReceipt = process.env.ACTQL_TEST_RESULT_STAGING_RECEIPT;
 if (parentReceipt === undefined) {
   coherence = await verifyLocalSourceRuntime(root);
 } else {
   coherence = JSON.parse(await fs.readFile(parentReceipt, 'utf8'));
   assert.equal(coherence.root, root);
   assertSourceRuntimeReceiptCurrent(coherence);
 }
 ({open}=await import('../../packages/node/index.mjs'));
 ({getSubmissionInput}=await import('../../packages/sdk/index.mjs'));
});

async function openPublicationFaultHost(root) {
  const client = await open({stateDir: root});
  return {client, close: () => client.close()};
}

function resultStagingSnapshot(root) {
  const database = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    return {
      records: database.prepare(`SELECT namespace, record_key AS key, revision, hex(body) AS body FROM actql_records
        WHERE namespace IN ('public_index', 'publication_payload', 'publication_payload_allocation',
          'publication_result_staging', 'committed_result', 'result_schema') ORDER BY namespace, record_key`).all(),
      reservations: database.prepare(`SELECT reservation_key AS key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
    };
  } finally {database.close();}
}

const foreignStagingTitle = 'ordinary Local leaves foreign sealed Result staging untouched on reopen';

test(foreignStagingTitle, async t => {
  const childRoot = process.env.ACTQL_TEST_RESULT_STAGING_CHILD;
  if (childRoot !== undefined) {
    const originals = new Set(resultStagingSnapshot(childRoot).reservations.map(row => row.key));
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      const result = Reflect.apply(exec, this, [sql]);
      if (sql === 'COMMIT' && this.location('main') === storePath(childRoot)) {
        const payloads = this.prepare(`SELECT record_key AS key, CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'publication_payload' AND revision >= 3`).all();
        if (payloads.some(row => !originals.has(row.key) && JSON.parse(row.body).state === 'sealed')) process.exit(77);
      }
      return result;
    });
    const {client, close} = await openPublicationFaultHost(childRoot);
    try {
      const run = await client.startSource('SELECT 17 AS id |> RESULT other', {format: 'aql'});
      await run.wait({signal: AbortSignal.timeout(15000)});
      assert.fail('The sealed publication boundary did not stop the process');
    } finally {await close();}
  }

  const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-cold-result-staging-'));
  const root = join(scratch, 'host');
  const receipt = join(scratch, 'source-runtime.json');
  await fs.writeFile(receipt, JSON.stringify(coherence), {flag: 'wx', mode: 0o600});
  let verified = false;
  t.after(async () => {
    if (verified) await rm(scratch, {recursive: true, force: true});
    else t.diagnostic(`Result staging fixture retained at ${scratch}`);
  });

  const first = await openPublicationFaultHost(root);
  let sibling;
  try {
    sibling = await first.client.startSource('SELECT 17 AS id |> RESULT answer', {format: 'aql'});
    assert.equal((await sibling.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  } finally {await first.close();}
  const [{key: siblingKey}, unexpected] = resultStagingSnapshot(root).reservations;
  assert.equal(unexpected, undefined);
  const directory = join(root, resultsDirectory);
  const siblingFile = join(directory, 'payload-' + siblingKey.slice(7));
  const siblingInode = (await stat(siblingFile, {bigint: true})).ino;
  const beforeFiles = (await readdir(directory, {recursive: true})).sort();

  const {NODE_TEST_CONTEXT: _outerContext, ...env} = process.env;
  const file = fileURLToPath(import.meta.url);
  const child = spawnSync(process.execPath, nodeTestArguments(['--test-name-pattern', '^' + foreignStagingTitle + '$', file]), {
    env: {...env, ACTQL_TEST_RESULT_STAGING_CHILD: root, ACTQL_TEST_RESULT_STAGING_RECEIPT: receipt},
    encoding: 'utf8', timeout: 30000,
  });
  assertPartialEffectSeedExit(child, file);

  const database = new DatabaseSync(storePath(root));
  try {
    const staged = database.prepare(`SELECT record_key AS key, CAST(body AS TEXT) AS body FROM actql_records
      WHERE namespace = 'publication_result_staging'`).get();
    assert.ok(staged);
    const [, ...facts] = staged.body.split('|');
    const replaced = Buffer.from([sibling.ref.runDefinitionCid, ...facts].join('|'));
    assert.equal(database.prepare(`UPDATE actql_records SET body = ?
      WHERE namespace = 'publication_result_staging' AND record_key = ?`).run(replaced, staged.key).changes, 1);
  } finally {database.close();}

  const interrupted = resultStagingSnapshot(root);
  assert.equal(interrupted.reservations.length, 2);
  assert.equal(interrupted.records.filter(row => row.namespace === 'publication_result_staging').length, 1);
  const interruptedFiles = (await readdir(directory, {recursive: true})).sort();
  assert.ok(interruptedFiles.some(name => !beforeFiles.includes(name)));

  const second = await openPublicationFaultHost(root);
  try {
    const original = await second.client.attach(sibling.ref);
    assert.deepEqual(await original.result('answer').all(), [{id: 17}]);
  } finally {await second.close();}
  assert.deepEqual(resultStagingSnapshot(root), interrupted);
  assert.equal((await stat(siblingFile, {bigint: true})).ino, siblingInode);
  assert.deepEqual((await readdir(directory, {recursive: true})).sort(), interruptedFiles);
  verified = true;
});

for (const [name, source, terminal] of [
  ['ordinary Local cold observation preserves the confirmed physical stop',
    'SELECT 9 AS answer', 'succeeded'],
  ['ordinary Local cold observation preserves a confirmed scalar failure',
    'SELECT TRY_TIMESTAMP(CAST(1 / 0 AS STRING)) AS value', 'failed'],
]) {
  test(name, async t => {
    const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-physical-stop-reply-'));
    let client;
    t.after(async () => {
      await client?.close();
      await rm(root, {recursive: true, force: true});
    });
    client = await open({stateDir: root});
    const original = await client.startSource(source, {
      format: 'sql', submissionRef: client.newSubmission({nonce: 'shared-status-stop'}),
    });
    const completed = await original.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(completed.status, terminal);
    if (terminal === 'failed') {
      assert.equal(completed.control.physical_stop, 'confirmed');
      assert.equal(completed.terminal_error.code, 'ACTQL_E_UNPUBLISHED_RUN');
      assert.match(completed.terminal_error.message, /evaluation\.arithmetic_failure/);
      assert.equal(completed.result_available, false);
      await assert.rejects(original.result('main').all(), {code: 'ResultUnavailable'});
    }
    await client.close();
    client = await open({stateDir: root});
    const retained = await client.attach(original.ref);
    const state = await retained.status();
    assert.equal(state.run_id, completed.run_id);
    assert.equal(state.status, terminal);
    assert.equal(state.result_available, terminal === 'succeeded');
    assert.equal(state.control.physical_stop, 'confirmed');
    assert.equal((await retained.status()).revision, state.revision);
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

test('ordinary Local cold delivery lookup only admits the selected attempt', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-selected-attempt-'));
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const result = run.result('answer');
  const selected = result.rows();
  assert.deepEqual(await Array.fromAsync(selected), [{x: 9}]);
  const original = await result.deliveryAttempt(selected.attemptId);
  assert.equal(original.kind, 'found');
  assert.equal(original.record.state, 'succeeded');
  assert.notEqual(original.hostReleaseReceipt, null);

  const sibling = result.rows();
  assert.deepEqual(await Array.fromAsync(sibling), [{x: 9}]);
  assert.notEqual(sibling.attemptId, selected.attemptId);
  const siblingOriginal = await result.deliveryAttempt(sibling.attemptId);
  assert.equal(siblingOriginal.kind, 'found');
  await client.close();

  const database = new DatabaseSync(storePath(stateDir));
  try {
    const heads = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'delivery_record_head'").all();
    assert.equal(heads.length, 2);
    const siblingHead = heads.find(({body}) =>
      JSON.parse(Buffer.from(body).toString('utf8')).delivery_attempt_cid ===
      siblingOriginal.record.delivery_attempt_cid);
    assert.ok(siblingHead);
    const changed = database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'delivery_record_head' AND record_key = ?")
      .run(Buffer.alloc(siblingHead.body.length, 0x78), siblingHead.record_key);
    assert.equal(changed.changes, 1);
  } finally { database.close(); }

  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  const reopened = retained.result('answer');
  assert.deepEqual(await reopened.deliveryAttempt(selected.attemptId), original);
  await assert.rejects(reopened.deliveryAttempt(sibling.attemptId), {code: 'ClientHostFailure'});
  assert.deepEqual(await reopened.deliveryAttempt(selected.attemptId), original);
  assertSourceRuntimeReceiptCurrent(coherence);
});

test('ordinary Local refuses changed terminal bytes after a lost COMMIT reply', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-changed-terminal-'));
  const path = storePath(stateDir);
  let client, changed, terminalKey, injected = 0, terminalWrites = 0;
  let reading = false;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });
  function terminal(database) {
    return database.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS wire FROM actql_records
      WHERE namespace = 'delivery_record_head' AND revision = 1`).get();
  }
  function retainedTerminal() {
    const database = new DatabaseSync(path, {readOnly: true});
    try {return {...terminal(database)};}
    finally {database.close();}
  }
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    if (!reading || sql !== 'COMMIT' || this.location() !== path) return Reflect.apply(exec, this, [sql]);
    const head = terminal(this);
    if (head === undefined || head.wire === changed) return Reflect.apply(exec, this, [sql]);
    terminalWrites++;
    const result = Reflect.apply(exec, this, [sql]);
    if (injected !== 0) return result;
    const record = JSON.parse(head.wire);
    assert.equal(record.state, 'succeeded');
    assert.equal(record.confirmed_byte_count, 8);
    changed = JSON.stringify({...record, confirmed_byte_count: 9});
    terminalKey = head.record_key;
    assert.equal(Buffer.byteLength(changed), Buffer.byteLength(head.wire));
    assert.equal(this.prepare(`UPDATE actql_records SET body = ?
      WHERE namespace = 'delivery_record_head' AND record_key = ? AND revision = ? AND body = ?`)
      .run(Buffer.from(changed), terminalKey, head.revision, Buffer.from(head.wire)).changes, 1);
    injected++;
    throw new Error('test lost the terminal COMMIT reply after the stored body changed');
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const reader = run.result('answer').rows();
  const rows = [];
  reading = true;
  await assert.rejects(async () => {for await (const row of reader) rows.push(row);},
    {attemptId: reader.attemptId, rowsYielded: 1});
  reading = false;
  assert.deepEqual(rows, [{x: 9}]);
  assert.equal(reader.state(), 'prefix');
  assert.deepEqual({injected, terminalWrites}, {injected: 1, terminalWrites: 1});
  assert.deepEqual(retainedTerminal(), {record_key: terminalKey, revision: 1, wire: changed});
  await client.close();
  client = await open({stateDir});
  const cold = (await client.attach(run.ref)).result('answer');
  await assert.rejects(cold.deliveryAttempt(reader.attemptId), {code: 'ClientHostFailure'});
  assert.deepEqual(retainedTerminal(), {record_key: terminalKey, revision: 1, wire: changed});
  assertSourceRuntimeReceiptCurrent(coherence);
});

function publicationClockRows(stateDir) {
  const database = new DatabaseSync(storePath(stateDir), {readOnly: true});
  try {
    return database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
  } finally { database.close(); }
}

function controlPublicationClock(t) {
  // Local captures its clock on open, so install a stable reader before opening.
  const now = Date.now;
  let selected;
  t.mock.method(Date, 'now', () => selected ?? now());
  return at => { selected = at; };
}

test('ordinary Local advances the same Result clock in order and refuses regressions', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-order-'));
  const setTime = controlPublicationClock(t);
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });
  client = await open({stateDir});
  const run = await client.start(program(9));
  const completed = await run.wait({signal: AbortSignal.timeout(15000)});
  assert.equal(completed.status, 'succeeded');
  const start = Date.now() + 1;
  const result = run.result('answer');
  const [initial, extra] = publicationClockRows(stateDir);
  assert.ok(initial);
  assert.equal(extra, undefined);
  assert.ok(Date.parse(Buffer.from(initial.body).toString('utf8')) < start);
  const {record_key: originalKey, revision: initialRevision} = initial;
  for (const {at, revision, available, requests = 1} of [
    {at: 0, revision: 0, available: true},
    {at: 20, revision: 1, available: true, requests: 2},
    {at: 10, revision: 1, available: false},
    {at: 20, revision: 1, available: true},
    {at: 30, revision: 2, available: true},
  ]) {
    setTime(start + at);
    if (available) {
      const descriptions = await Promise.all(Array.from({length: requests}, () => result.describe()));
      assert.deepEqual(descriptions.map(description => description.resultName), Array(requests).fill('answer'));
    } else {
      await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
    }
    const clocks = publicationClockRows(stateDir);
    assert.equal(clocks.length, 1);
    const [clock] = clocks;
    assert.equal(clock.record_key, originalKey);
    assert.equal(clock.revision, initialRevision + 1 + revision);
    assert.equal(Buffer.from(clock.body).toString('utf8'),
      new Date(start + (available ? at : 20)).toISOString());
  }
  await client.close();
  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  assert.equal((await retained.status()).run_id, completed.run_id);
  setTime(start + 20);
  await assert.rejects(retained.result('answer').describe(), {code: 'ClientHostFailure'});
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, initialRevision + 3, new Date(start + 30).toISOString()]]);
  setTime(start + 30);
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, initialRevision + 3, new Date(start + 30).toISOString()]]);
  setTime(start + 31);
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, initialRevision + 4, new Date(start + 31).toISOString()]]);
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const [condition, refusedBody, descriptionCode = 'ClientHostFailure'] of [
  ['future floor', Buffer.from('2099-01-01T00:00:00.000Z')],
  ['damaged record', Buffer.of(0xff)],
  ['malformed timestamp', Buffer.from('not-a-timestamp')],
  ['record over its read limit', Buffer.alloc(65, 0x20), 'ResultDescriptionUnavailable'],
]) {
  test(`ordinary Local keeps an unreadable Result clock (${condition}) without opening a delivery`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-floor-'));
    let client;
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.equal((await run.result('answer').describe()).resultName, 'answer');
    assert.equal((await run.status()).result_availability.answer.state, 'available');
    await client.close();

    const database = new DatabaseSync(storePath(stateDir));
    let clock;
    try {
      const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
      assert.equal(clocks.length, 1);
      clock = clocks[0];
      assert.match(Buffer.from(clock.body).toString('utf8'), /^\d{4}-\d{2}-\d{2}T/u);
      assert.equal(database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(refusedBody, clock.record_key).changes, 1);
    } finally { database.close(); }

    client = await open({stateDir});
    const reopened = await client.attach(run.ref);
    const state = await reopened.status();
    assert.equal(state.status, 'succeeded');
    assert.equal(state.result_availability.answer.state, 'unknown');
    assert.equal(state.result_availability.answer.reason, 'clock_uncertain');
    const {observed_at: firstObservation, ...availability} = state.result_availability.answer;
    const {observed_at: secondObservation, ...repeated} = (await reopened.status()).result_availability.answer;
    assert.deepEqual(repeated, availability);
    assert.ok(Date.parse(secondObservation) >= Date.parse(firstObservation));
    if (condition === 'future floor') {
      assert.ok(Date.parse(secondObservation) < Date.parse(refusedBody.toString('utf8')));
    }
    await assert.rejects(reopened.result('answer').describe(), {code: descriptionCode});
    await client.close();

    const persisted = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const stored = persisted.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'trusted_clock' AND record_key = ?")
        .get(clock.record_key);
      assert.equal(stored.revision, clock.revision);
      assert.deepEqual(Buffer.from(stored.body), refusedBody);
      const attempts = persisted.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'delivery_attempt'").get();
      assert.equal(attempts.count, 0);
    } finally { persisted.close(); }
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

for (const missing of [true, false]) {
  test(`ordinary Local refuses a second Result description with a ${missing ? 'missing' : 'rolled-back'} confirmed clock`, async t => {
    const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-lost-'));
    const stateDir = join(scratch, 'host');
    const setTime = controlPublicationClock(t);
    let session, database;
    t.after(async () => {
      database?.close();
      try { await session?.close(); }
      finally {
        await rm(scratch, {recursive: true, force: true});
      }
    });
    session = await openPublicationFaultHost(stateDir);
    const run = await session.client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    database = new DatabaseSync(storePath(stateDir));
    const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'");
    const usage = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key");
    const [initial, extraInitial] = clocks.all();
    assert.ok(initial);
    assert.equal(extraInitial, undefined);
    const start = Date.now();
    setTime(start + 2);
    const result = run.result('answer');
    assert.equal((await result.describe()).resultName, 'answer');
    const [original] = clocks.all();
    assert.equal(original.record_key, initial.record_key);
    assert.equal(original.revision, initial.revision + 1);
    assert.equal(Buffer.from(original.body).toString(), new Date(start + 2).toISOString());
    const originalUsage = usage.all();
    assert.equal(originalUsage.length, 1);

    const changed = missing
      ? database.prepare("DELETE FROM actql_records WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(original.record_key)
      : database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(Buffer.from(new Date(start).toISOString()), original.record_key);
    assert.equal(changed.changes, 1);
    const changedClocks = clocks.all();
    assert.equal(changedClocks.length, missing ? 0 : 1);
    setTime(start + 3);
    await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
    const status = await run.status();
    assert.equal(status.status, 'succeeded');
    assert.equal(status.result_availability.answer.state, 'unknown');
    assert.equal(status.result_availability.answer.reason, 'clock_uncertain');
    assert.deepEqual(clocks.all(), changedClocks);
    assert.deepEqual(usage.all(), originalUsage);

    await session.close();
    session = await openPublicationFaultHost(stateDir);
    const retained = await session.client.attach(run.ref);
    assert.equal((await retained.result('answer').describe()).resultName, 'answer');
    const recoveredClocks = clocks.all();
    const [recovered, extra] = recoveredClocks;
    assert.equal(extra, undefined);
    assert.equal(recovered.record_key, original.record_key);
    assert.equal(recovered.revision, missing ? 0 : original.revision + 1);
    assert.equal(Buffer.from(recovered.body).toString(), new Date(start + 3).toISOString());
    const recoveredUsage = usage.all();
    assert.equal(recoveredUsage.length, 2);

    await session.close();
    session = await openPublicationFaultHost(stateDir);
    const reopened = await session.client.attach(run.ref);
    setTime(start + 2);
    await assert.rejects(reopened.result('answer').describe(), {code: 'ClientHostFailure'});
    assert.deepEqual(clocks.all(), recoveredClocks);
    assert.deepEqual(usage.all(), recoveredUsage);
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

const program = n => ({version:'actql/0.1',id:'prepared-journal-failure',stages:[{id:'main',inputs:{},steps:[{as:'v',values:{schema:{x:{type:'number',nullable:false}},rows:[{x:n}]}}],results:{rows:{from:'v',fields:['x']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}});

// The ordinary submission owner prepares the Run before inserting its
// Journal row and reserving physical START. Fail that insert on the
// disposable Journal to exercise the original cleanup path.
test('funded adopted but undispatched preparations retire after journal write failure', {timeout:30000}, async()=>{
 const stateDir=await mkdtemp(join(tmpdir(),'actql-prepared-journal-failure-'));
 let db=await open({stateDir}), storage, successful=false;
 try {
  storage=new DatabaseSync(storePath(stateDir));
  storage.exec(`CREATE TRIGGER test_prepared_journal_failure BEFORE INSERT ON actql_records
    WHEN NEW.namespace = 'client_runs' BEGIN SELECT RAISE(ABORT, 'test_after_prepared_adoption'); END`);
  const outcomes=await Promise.allSettled([db.start(program(1)),db.start(program(2))]);
  assert.deepEqual(outcomes.map(result=>result.status),['rejected','rejected']);
  const callerSnapshots=outcomes.map(result=>getSubmissionInput(result.reason));
  assert.deepEqual(callerSnapshots.map(value=>value.input.stages[0].steps[0].values.rows[0].x),[1,2]);
  assert.ok(callerSnapshots.every(Object.isFrozen));
  assert.equal(storage.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get().n,0);
  storage.exec('DROP TRIGGER test_prepared_journal_failure');storage.close();storage=undefined;
  // Handler finally is complete but dispatch never began. Only the fixed
  // registry close path may return these original manager/handler holders.
  await db.close();db=undefined;
  const publication=new DatabaseSync(storePath(stateDir),{readOnly:true});
  try {
   assert.equal(publication.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'public_index'").get().n,0);
   assert.equal(publication.prepare("SELECT COUNT(*) AS n FROM actql_capacity WHERE namespace = 'publication_payload'").get().n,0);
  } finally { publication.close(); }
  for(let i=0;i<outcomes.length;i++) assert.equal(getSubmissionInput(outcomes[i].reason),callerSnapshots[i]);
  db=await open({stateDir});
  const run=await db.start(program(9));
  assert.equal((await run.wait({signal:AbortSignal.timeout(10000)})).status,'succeeded');
  assert.deepEqual(await run.result('answer').all(),[{x:9}]);
  await db.close();db=undefined;successful=true;
 } finally {
  storage?.close();
  if(!successful) console.error('preserved preparation journal failure state',stateDir);
  if(db!==undefined) await db.close().catch(error=>console.error('original cleanup remains pending',error));
  assertSourceRuntimeReceiptCurrent(coherence);
  if(successful) await rm(stateDir,{recursive:true,force:true});
 }
});

test('ordinary Local cold opening defers all clock reads to the selected Result', async t => {
  const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-clock-selection-'));
  const stateDir = join(scratch, 'host');
  let session, database, passed = false;
  t.after(async () => {
    database?.close();
    try { await session?.close(); }
    finally {
      if (passed) await rm(scratch, {recursive: true, force: true});
      else t.diagnostic(`retained root: ${scratch}`);
    }
  });

  session = await openPublicationFaultHost(stateDir);
  const run = await session.client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  assert.equal((await run.result('answer').describe()).resultName, 'answer');
  await session.close();
  session = undefined;

  const path = storePath(stateDir);
  database = new DatabaseSync(path);
  const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock' ORDER BY record_key");
  const insert = database.prepare("INSERT INTO actql_records (namespace, record_key, revision, body) VALUES ('trusted_clock', ?, 0, ?)");
  const [selected, unexpected] = clocks.all();
  assert.ok(selected);
  assert.equal(unexpected, undefined);
  const unrelatedKeys = Array.from({length: 8}, (_, index) =>
    'sha256:' + createHash('sha256').update('unrelated-clock-' + index).digest('hex'));
  for (const key of unrelatedKeys) assert.equal(insert.run(key, Buffer.from('invalid clock')).changes, 1);
  const originals = clocks.all();
  assert.equal(originals.length, 9);
  const grantUses = database.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key`);
  const originalUses = grantUses.all();
  assert.equal(originalUses.length, 1);
  const deliveryAttempts = database.prepare(`SELECT count(*) AS count FROM actql_records
    WHERE namespace = 'delivery_attempt'`);

  const reads = [];
  let refuseSelectedRead = false;
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location() === path && /^SELECT\b/iu.test(sql) && /\bactql_records\b/u.test(sql)) {
      for (const method of ['get', 'all', 'iterate']) {
        statement[method] = new Proxy(statement[method], {
          apply(read, receiver, parameters) {
            const [bindings, key] = parameters;
            const namespace = typeof bindings === 'object' && bindings !== null ? bindings['?1'] : bindings;
            const recordKey = typeof bindings === 'object' && bindings !== null ? bindings['?2'] : key;
            if (namespace === 'trusted_clock' || /['"]trusted_clock['"]/u.test(sql)) {
              reads.push({method, key: recordKey ?? null});
              if (refuseSelectedRead && recordKey === selected.record_key) {
                throw Object.assign(new Error('selected clock point read failed'), {code: 'SQLITE_IOERR'});
              }
            }
            return Reflect.apply(read, receiver, parameters);
          },
        });
      }
    }
    return statement;
  });

  session = await openPublicationFaultHost(stateDir);
  const retained = await session.client.attach(run.ref);
  assert.deepEqual(reads, [], 'cold open and attach read no clock rows');
  assert.deepEqual(clocks.all(), originals);
  refuseSelectedRead = true;
  await assert.rejects(retained.result('answer').describe(), {code: 'ResultDescriptionUnavailable'});
  refuseSelectedRead = false;
  assert.ok(reads.length > 0, 'the refusal comes from the selected clock lookup');
  assert.deepEqual([...new Set(reads.map(row => row.key))], [selected.record_key]);
  assert.deepEqual(clocks.all(), originals);
  assert.deepEqual(grantUses.all(), originalUses);
  assert.equal(deliveryAttempts.get().count, 0);
  reads.length = 0;
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.ok(reads.length > 0, 'the observer sees the selected clock lookup');
  assert.deepEqual([...new Set(reads.map(row => row.key))], [selected.record_key]);
  assert.deepEqual(clocks.all().filter(row => unrelatedKeys.includes(row.record_key)),
    originals.filter(row => unrelatedKeys.includes(row.record_key)));
  const recoveredUses = grantUses.all();
  assert.equal(recoveredUses.length, 2);
  assert.deepEqual(recoveredUses.filter(row => row.record_key === originalUses[0].record_key), originalUses);
  assert.equal(deliveryAttempts.get().count, 0);
  t.diagnostic(`cold reads 0, selected point reads ${reads.length}, unrelated clocks ${unrelatedKeys.length}`);
  passed = true;
});

test('ordinary Local observes a same-size valid replacement of the confirmed Result clock', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-replacement-'));
  const setTime = controlPublicationClock(t);
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const start = Date.now();
  setTime(start);
  const result = run.result('answer');
  assert.equal((await result.describe()).resultName, 'answer');
  const [original, unexpected] = publicationClockRows(stateDir);
  assert.ok(original);
  assert.equal(unexpected, undefined);

  const publication = new DatabaseSync(storePath(stateDir));
  const replacement = Buffer.from(new Date(start + 2).toISOString());
  t.after(() => publication.close());
  assert.equal(replacement.byteLength, original.body.byteLength);
  assert.equal(publication.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
    .run(replacement, original.record_key).changes, 1);
  const replaced = publicationClockRows(stateDir);
  assert.deepEqual(replaced.map(row => [row.record_key, row.revision, Buffer.from(row.body)]),
    [[original.record_key, original.revision, replacement]]);
  const grantUsage = publication.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key");
  const before = grantUsage.all();
  assert.equal(before.length, 1);

  setTime(start + 1);
  await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
  const refused = await run.status();
  assert.equal(refused.status, 'succeeded');
  assert.equal(refused.result_availability.answer.state, 'unknown');
  assert.equal(refused.result_availability.answer.reason, 'clock_uncertain');
  assert.deepEqual(publicationClockRows(stateDir), replaced);
  assert.deepEqual(grantUsage.all(), before);

  setTime(start + 3);
  assert.equal((await result.describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row => [row.record_key, row.revision, Buffer.from(row.body)]),
    [[original.record_key, original.revision + 1, Buffer.from(new Date(start + 3).toISOString())]]);
  assert.equal(grantUsage.all().length, 2);
  await client.close();
  client = undefined;
  assertSourceRuntimeReceiptCurrent(coherence);
});
