import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {mock} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {RunReference} from '@actql/node';
import {signCheckpointAnswer, type RunState, type SubmissionReference} from '@actql/sdk';
import {holdAdoptedSalesforceUpdate, openUpdateHost, salesforceUpdateSigner, token, type UpdateHost} from
  '../connectors/salesforce/test/adopted-salesforce-update.fixture.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

type Input = Readonly<{host: UpdateHost; ref: RunReference; submission: SubmissionReference;
  checkpoint: NonNullable<RunState['checkpoint']>; loseCloseReply: boolean}>;
type Observation = {pid: number; status: RunState};

function faultApprovalCommit(input: Input) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(input.host.directory, stateDirectory, journalDatabaseFile);
  const readRun = `SELECT record_key, revision FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`;
  const reader = new DatabaseSync(path, {readOnly: true});
  const original = (() => {
    try {
      const row = reader.prepare(readRun).get(input.ref.runDefinitionCid);
      assert.ok(row && typeof row.revision === 'number');
      return row;
    } finally {
      reader.close();
    }
  })();
  let writer: DatabaseSync | undefined;
  let sqliteIssue: unknown;
  const calls = {rollback: 0, begin: 0, close: 0, physicalClose: 0};
  const execute = DatabaseSync.prototype.exec;
  const close = DatabaseSync.prototype.close;
  const execHook = mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (this === writer && (sql === 'BEGIN' || sql.startsWith('BEGIN '))) calls.begin++;
    if (this === writer && sql === 'ROLLBACK') {
      calls.rollback++;
      assert.equal(this.isTransaction, true);
      throw new Error('FixtureApprovalRollbackUnavailable');
    }
    if (writer !== undefined || sql !== 'COMMIT' || this.location('main') !== path) return execute.call(this, sql);
    const row = this.prepare(readRun).get(input.ref.runDefinitionCid);
    if (row?.revision === original.revision) return execute.call(this, sql);
    assert.equal(row?.record_key, original.record_key);
    assert.equal(row?.revision, Number(original.revision) + 1);
    assert.equal(this.isTransaction, true);
    assert.equal(this.prepare('PRAGMA foreign_keys').get()?.foreign_keys, 1);
    writer = this;
    // The original approval COMMIT fails in SQLite. Its unfinished Write is the close owner.
    execute.call(this, `CREATE TEMP TABLE approval_parent(id INTEGER PRIMARY KEY);
      CREATE TEMP TABLE approval_child(id INTEGER REFERENCES approval_parent(id) DEFERRABLE INITIALLY DEFERRED);
      INSERT INTO approval_child VALUES (1);`);
    try {
      return execute.call(this, sql);
    } catch (error) {
      sqliteIssue = error;
      throw error;
    }
  });
  const closeHook = mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    if (this !== writer) return close.call(this);
    calls.close++;
    const result = close.call(this);
    assert.equal(this.isOpen, false);
    calls.physicalClose++;
    if (input.loseCloseReply && calls.close === 1) throw new Error('FixtureApprovalCloseReplyLost');
    return result;
  });
  return {
    beforeClose() {
      assert.deepEqual(calls, {rollback: 1, begin: 0, close: 0, physicalClose: 0});
      assert.equal(writer?.isOpen, true);
      assert.equal(writer.isTransaction, true);
      assert.equal((sqliteIssue as {errcode?: number} | undefined)?.errcode, 787);
    },
    afterClose() {
      assert.deepEqual(calls, {rollback: 1, begin: 0, close: 1, physicalClose: 1});
      assert.equal(writer?.isOpen, false);
    },
    restore() {
      execHook.mock.restore();
      closeHook.mock.restore();
    },
  };
}

async function checkHost(input: Input, fault: boolean): Promise<Observation> {
  setDefaultCACertificates([...getCACertificates('default'), input.host.ca]);
  const host = await openUpdateHost(input.host);
  const client = await host.client(token);
  const original = await client.lookupSubmission(input.submission);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.admission.ref, input.ref);
  const run = await client.attach(input.ref);
  assert.deepEqual(run.ref, input.ref);
  const status = await run.status();
  assert.equal(status.status, 'waiting_checkpoint');
  assert.equal(status.result_available, false);
  assert.deepEqual(status.checkpoint, input.checkpoint);
  const checkpointQuery = {checkpointId: input.checkpoint.checkpoint_id};
  const {items: [checkpoint, ...others]} = await client.checkpoints(checkpointQuery);
  assert.equal(others.length, 0);
  assert.ok(checkpoint);
  assert.equal(checkpoint.checkpointCid, input.checkpoint.checkpoint_cid);
  if (fault) {
    const signer = await salesforceUpdateSigner(input.host.directory, input.ref.authorityScopeCid);
    const signed = await signCheckpointAnswer(checkpoint, 'approved', signer);
    const cut = faultApprovalCommit(input);
    try {
      await assert.rejects(client.resolveCheckpoints([signed]), {code: 'ResolutionUnknown'});
      await assert.rejects(client.checkpoints(checkpointQuery), {code: 'CheckpointLookupUnavailable', status: 503});
      await assert.rejects(client.resolveCheckpoints([signed]), {code: 'ResolutionUnknown'});
      cut.beforeClose();
      await client.close();
      if (input.loseCloseReply) {
        await assert.rejects(host.close(), {code: 'ClientCleanupPending'});
        cut.afterClose();
      }
      await host.close();
      cut.afterClose();
    } finally {
      cut.restore();
    }
  } else {
    await client.close();
    await host.close();
  }
  return {pid: process.pid, status};
}

async function inFreshProcess(mode: 'observe' | 'fault', input: Input) {
  const child = fork(fileURLToPath(import.meta.url), ['adopted-fenced-close', mode]);
  const closed = once(child, 'close');
  try {
    const response = Promise.race([
      once(child, 'message').then(([message]) => message as Observation),
      closed.then(([code, signal]) => {throw new Error(`Fenced approval worker exited before reporting (${code ?? signal})`);}),
    ]);
    child.send(input);
    const observed = await response;
    assert.deepEqual(await closed, [0, null]);
    return observed;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
  }
}

if (process.argv[2] === 'adopted-fenced-close') {
  const [input] = await once(process, 'message') as [Input];
  const observation = await checkHost(input, process.argv[3] === 'fault');
  process.send!(observation);
  process.disconnect!();
} else {
  for (const loseCloseReply of [false, true]) {
    const scenario = loseCloseReply ? 'after losing its reply' : 'on the first attempt';
    test(`adopted HTTPS closes the original fenced approval Journal ${scenario}`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `adopted-fenced-close-${loseCloseReply}`,
        {withSource: true, initialTransport: 'https'});
      const {hostInput, run, held, org, submissionRef, writes} = fixture;
      assert.ok(held.checkpoint);
      const input = {host: hostInput, ref: run.ref, submission: submissionRef, checkpoint: held.checkpoint, loseCloseReply};
      const traffic = org.seen.length;
      assert.deepEqual(writes(), []);
      const before = await inFreshProcess('observe', input);
      const interrupted = await inFreshProcess('fault', input);
      const after = await inFreshProcess('observe', input);
      assert.equal(new Set([process.pid, before.pid, interrupted.pid, after.pid]).size, 4);
      assert.equal(before.status.run_id, held.run_id);
      assert.deepEqual(interrupted.status, before.status);
      assert.deepEqual(after.status, before.status);
      assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length, 1);
      assert.equal(org.seen.length, traffic);
      assert.deepEqual(writes(), []);
    });
  }
}
