import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readFile, stat, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import crypto from 'node:crypto';
import {syncBuiltinESMExports} from 'node:module';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';

// Real source-checkout Host/Common/SQLite/Store/Reviewer. Each case owns a new
// project; no retained failed Run, private signing port or native-sign double.
async function originalCheckpoint(t, operation) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-local-checkpoint-authority-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  let client, primary;
  const readJournal = observeHostSqlite(t, value =>
    basename(value) === 'client.sqlite3' && basename(dirname(value)) === 'state');
  process.chdir(project.directory);
  t.diagnostic(JSON.stringify({project: project.directory}));
  const connect = async () => client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  const close = async () => {await client.close(); client = undefined;};
  const target = async () => {
    const original = await stat('mock/data.json', {bigint: true});
    return {bytes: await readFile('mock/data.json', 'utf8'),
      dev: original.dev.toString(), ino: original.ino.toString(),
      mtimeNs: original.mtimeNs.toString()};
  };
  const signingRecords = () => {
    assert.equal(client, undefined, 'Inspect original DB only after actual Host close');
    return readJournal(prepare => prepare(
      "SELECT body FROM actql_records WHERE namespace = 'client_local_signing' ORDER BY record_key",
    ).all().map(row => JSON.parse(Buffer.from(row.body).toString('utf8'))));
  };
  const replaceSigningBody = body => {
    assert.equal(client, undefined, 'Change the retained test record only after Host close');
    const database = new DatabaseSync(readJournal((_, path) => path));
    try {
      const rows = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_local_signing'").all();
      assert.equal(rows.length, 1);
      assert.equal(database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_local_signing'")
        .run(body).changes, 1);
      return rows[0].body;
    } finally {database.close();}
  };
  try {
    await connect();
    const before = await target();
    const execution = await client.startSource(await readFile('churn-risk.aql', 'utf8'),
      {format: 'aql', stopBefore: 'commit'});
    const waiting = await execution.wait();
    assert.equal(waiting.status, 'waiting_checkpoint');
    const page = await client.checkpoints({checkpointId: waiting.checkpoint.id});
    assert.equal(page.items.length, 1);
    const summary = page.items[0];
    const key = await readFile('.actql/mock-account/reviewer.pem');
    const review = Buffer.from((await client.reviewCheckpoint(summary)).bytes);
    assert.deepEqual(await target(), before);
    await operation({connect, close, target, signingRecords, replaceSigningBody, before, key, review,
      ref: structuredClone(execution.ref), summary, runId: waiting.run_id,
      current: () => client});
  } catch (cause) {primary = cause;}
  finally {
    try {if (client !== undefined) await close();}
    catch (cause) {primary = primary === undefined ? cause :
      new AggregateError([primary, cause], 'Original authority counter and Host cleanup failed');}
    finally {process.chdir(cwd);}
  }
  if (primary !== undefined) throw primary;
}

test('actual Local rejection stays cancelled across reopen without target writes or a replacement approval', async t => {
  await originalCheckpoint(t, async f => {
    const response = await f.current().reject(f.summary.checkpointId);
    assert.equal(response.results.length, 1);
    assert.equal(response.results[0].status, 'committed');
    const resolution = JSON.parse(response.signed[0].resolutionWire);
    assert.equal(resolution.decision, 'rejected');
    assert.equal(resolution.run_id, f.runId);
    assert.equal(resolution.checkpoint_cid, f.summary.checkpointCid);
    assert.equal(response.signed[0].approvalEvidenceWire, '');
    const execution = await f.current().attach(f.ref);
    assert.equal((await execution.wait()).status, 'cancelled');
    assert.deepEqual(await f.target(), f.before);
    await f.close();
    const records = f.signingRecords();
    assert.equal(records.length, 1);
    assert.equal(records[0].decision, 'rejected');
    assert.deepEqual(Object.keys(records[0].signatures), ['resolution']);
    assert.equal(records[0].signatures.resolution.state, 'saved');
    await f.connect();
    assert.equal((await (await f.current().attach(f.ref)).status()).status, 'cancelled');
    await assert.rejects(f.current().approve(f.summary.checkpointId), {code: 'CheckpointUnavailable'});
    assert.deepEqual(await f.target(), f.before);
    assert.deepEqual(await readFile('.actql/mock-account/reviewer.pem'), f.key);
    await f.close();
    assert.deepEqual(f.signingRecords(), records, 'No replacement signing operation on rejected recovery');
  });
});

test('actual Local current Account Deny blocks signing after reopen without a claim or target write', async t => {
  await originalCheckpoint(t, async f => {
    await f.close();
    const path = '.actql/mock-account/account.json';
    const account = JSON.parse(await readFile(path, 'utf8'));
    const sign = account.entries.filter(entry => entry.operation?.any_of?.includes('sign'));
    assert.equal(sign.length, 1, 'Restrict the actual existing signing rule only');
    sign[0].outcome = 'deny';
    const wire = JSON.stringify(account);
    await writeFile(path, wire, {mode: 0o600});
    await f.connect();
    assert.equal(await readFile(path, 'utf8'), wire, 'Reopen must not overwrite operator Deny');
    assert.deepEqual(Buffer.from((await f.current().reviewCheckpoint(f.summary)).bytes), f.review);
    await assert.rejects(f.current().approve(f.summary.checkpointId), cause => {
      assert.equal(cause.code, 'ExecutionAuthorizationDenied');
      assert.equal(cause.authorization?.action, 'deny');
      assert.equal(cause.authorization?.tuple?.operation, 'sign');
      return true;
    });
    assert.equal((await (await f.current().attach(f.ref)).status()).status, 'waiting_checkpoint');
    assert.equal((await f.current().checkpoints({checkpointId: f.summary.checkpointId})).items.length, 1);
    assert.deepEqual(await f.target(), f.before);
    assert.deepEqual(await readFile('.actql/mock-account/reviewer.pem'), f.key);
    await f.close();
    assert.deepEqual(f.signingRecords(), [], 'Current Deny precedes the original physical signing claim');
  });
});


for (const {retainedState, title} of [
  {retainedState: undefined, title: 'a refused signing Write leaves the original Checkpoint pending across reopen'},
  {retainedState: 'claimed', title: 'an unconfirmed signature stays claimed across reopen without signing again'},
  {retainedState: 'saved', title: 'a saved signing outcome survives reopen without replacement or another signature'},
]) {
  test(title, async t => {
    const commit = DatabaseSync.prototype.exec;
    const prepare = DatabaseSync.prototype.prepare;
    const sign = crypto.sign;
    const lostReply = new Error('FixtureSigningCommitReplyLost');
    let faultArmed = false, faults = 0, measureSign = false, signatures = 0;
    let reviewerPublicKey;
    t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
      const path = this.location('main');
      if (faultArmed && sql === 'COMMIT' && path?.endsWith('/state/client.sqlite3')) {
        const selected = prepare.call(this, `SELECT 1 FROM actql_records WHERE namespace = 'client_local_signing'
          AND (? = 0 OR json_extract(CAST(body AS TEXT), '$.signatures.resolution.state') = 'saved') LIMIT 1`)
          .get(retainedState === undefined ? 0 : 1);
        if (selected) {
          faultArmed = false;
          faults++;
          if (retainedState === 'saved') commit.call(this, sql);
          throw lostReply;
        }
      }
      return commit.call(this, sql);
    });
    t.mock.method(crypto, 'sign', function(...args) {
      if (measureSign && crypto.createPublicKey(args[2])
        .export({type: 'spki', format: 'der'}).equals(reviewerPublicKey)) signatures++;
      return Reflect.apply(sign, this, args);
    });
    syncBuiltinESMExports();
    t.after(() => {
      t.mock.restoreAll();
      syncBuiltinESMExports();
    });
    async function signing(operation) {
      measureSign = true;
      try {return await operation();}
      finally {measureSign = false;}
    }
    await originalCheckpoint(t, async f => {
      reviewerPublicKey = crypto.createPublicKey(f.key).export({type: 'spki', format: 'der'});
      faultArmed = true;
      try {
        await signing(() =>
          assert.rejects(f.current().reject(f.summary.checkpointId), {code: 'LocalSigningUnknown'}));
      } finally {faultArmed = false;}
      assert.equal(faults, 1);
      assert.equal(signatures, retainedState === undefined ? 0 : 1);
      assert.deepEqual(await f.target(), f.before);
      await f.close();
      const saved = f.signingRecords();
      if (retainedState !== undefined) {
        assert.equal(saved.length, 1);
        assert.equal(saved[0].signatures.resolution.state, retainedState);
      } else assert.deepEqual(saved, []);
      await f.connect();
      const run = await f.current().attach(f.ref);
      assert.equal((await run.status()).status, 'waiting_checkpoint');
      assert.deepEqual(Buffer.from((await f.current().reviewCheckpoint(f.summary)).bytes), f.review);
      if (retainedState !== undefined) {
        await signing(() =>
          assert.rejects(f.current().approve(f.summary.checkpointId), {code: 'LocalSigningOriginalConflict'}));
        await f.close();
        assert.deepEqual(f.signingRecords(), saved);
        await f.connect();
      }
      if (retainedState === 'saved') {
        await f.close();
        const body = f.replaceSigningBody(Buffer.alloc(32769, 0x20));
        await f.connect();
        await signing(() =>
          assert.rejects(f.current().reject(f.summary.checkpointId), {code: 'LocalSigningOriginalConflict'}));
        await f.close();
        assert.equal(f.replaceSigningBody(body).length, 32769);
        assert.deepEqual(f.signingRecords(), saved);
        const forged = structuredClone(saved[0]);
        const proof = forged.signatures.resolution;
        const use = {...JSON.parse(proof.useWire), use_id: 'another-valid-but-unclaimed-use'};
        proof.useWire = canonicalJson(use);
        proof.useCid = 'sha256:' + crypto.createHash('sha256').update(proof.useWire).digest('hex');
        const forgedWire = Buffer.from(canonicalJson(forged));
        assert.deepEqual(Buffer.from(f.replaceSigningBody(forgedWire)), Buffer.from(body));
        await f.connect();
        await signing(() =>
          assert.rejects(f.current().reject(f.summary.checkpointId), {code: 'LocalSigningOriginalConflict'}));
        assert.equal(signatures, 1);
        assert.deepEqual(await f.target(), f.before);
        await f.close();
        assert.deepEqual(Buffer.from(f.replaceSigningBody(body)), forgedWire);
        assert.deepEqual(f.signingRecords(), saved);
        await f.connect();
      }
      if (retainedState === 'claimed') {
        await signing(() =>
          assert.rejects(f.current().reject(f.summary.checkpointId), {code: 'LocalSigningUnknown'}));
        const unresolved = await f.current().attach(f.ref);
        assert.equal((await unresolved.status()).status, 'waiting_checkpoint');
      } else {
        const response = await signing(() => f.current().reject(f.summary.checkpointId));
        assert.equal(response.results[0].status, 'committed');
        assert.equal((await (await f.current().attach(f.ref)).wait()).status, 'cancelled');
      }
      assert.equal(signatures, 1);
      assert.deepEqual(await f.target(), f.before);
      await f.close();
      const records = f.signingRecords();
      assert.equal(records.length, 1);
      assert.equal(records[0].signatures.resolution.state, retainedState === 'claimed' ? 'claimed' : 'saved');
      if (retainedState !== undefined) assert.deepEqual(records[0].signatures, saved[0].signatures);
    });
  });
}
