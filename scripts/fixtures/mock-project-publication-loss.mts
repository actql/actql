// Run only in the isolated, signed two-Model Project. The Writer really
// commits. The lost acknowledgement must fence its owner until a new process
// observes the exact publication and settles the original Run.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, statSync, writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const [phase, handoffPath] = process.argv.slice(2);
assert(phase === 'approve' || phase === 'reconcile');
const handoff = JSON.parse(readFileSync(handoffPath, 'utf8'));
const {namespaceId, authorityScopeCid, runDefinitionCid} = handoff.ref;
const database = resolve('.actql/state/client.sqlite3');
const receiptPath = handoffPath + '.publication-commit.json';
const digest = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

function publication(db: DatabaseSync) {
  const heads = db.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'public_index' AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).all(runDefinitionCid);
  if (heads.length === 0) return;
  assert.equal(heads.length, 1);
  const [head] = heads;
  assert(head.body instanceof Uint8Array);
  const [version, scope] = JSON.parse(Buffer.from(head.body).toString('utf8'));
  assert.equal(version, 'committed-publication-head-v1');
  assert.deepEqual(scope.slice(0, 3), [namespaceId, authorityScopeCid, runDefinitionCid]);
  const receipts = db.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'client_effect_row_receipt' ORDER BY record_key`).all();
  assert.equal(receipts.length, 2);
  return [head, ...receipts].map(({record_key, revision, body}) => {
    assert(body instanceof Uint8Array);
    return {key: record_key, revision, digest: digest(body)};
  });
}

function durablePublication() {
  const db = new DatabaseSync(database, {readOnly: true});
  try {return publication(db);} finally {db.close();}
}

function claimedLeaseExpiry() {
  const db = new DatabaseSync(database, {readOnly: true});
  try {
    const rows = db.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records
      WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .all(runDefinitionCid);
    assert.equal(rows.length, 1);
    assert.equal(typeof rows[0].wire, 'string');
    const saved = JSON.parse(JSON.parse(String(rows[0].wire)).checkpoint);
    const {resolution} = JSON.parse(saved.verified_wire);
    assert.equal(resolution.run_id, handoff.runId);
    assert.equal(resolution.run_definition_cid, runDefinitionCid);
    assert.equal(resolution.checkpoint_cid, handoff.summary.checkpointCid);
    assert.equal(resolution.review_projection_cid, handoff.summary.reviewProjectionCid);
    assert.equal(resolution.decision, 'approved');
    assert.equal(resolution.resolution_cid, saved.resolution_cid);
    const claim = JSON.parse(saved.resume_intent);
    assert.equal(claim.state, 'claimed');
    const expires = Number(claim.lease_expires_ms);
    assert(Number.isSafeInteger(expires) && expires > 0 && expires <= Date.parse(handoff.summary.expiresAt));
    return expires;
  } finally {db.close();}
}

function target() {
  const path = 'mock/data.json';
  assert.equal(readFileSync(path, 'utf8'), handoff.expectedBytes);
  const {dev, ino, mtimeNs} = statSync(path, {bigint: true});
  return [dev, ino, mtimeNs].map(String);
}

const run = () => import(new URL('./workflow.mjs', import.meta.url).href);
if (phase === 'approve') {
  assert.equal(durablePublication(), undefined);
  const {exec} = DatabaseSync.prototype;
  let committed: ReturnType<typeof publication>;
  DatabaseSync.prototype.exec = function(sql) {
    if (sql === 'COMMIT' && !committed && this.location('main') === database) {
      const original = publication(this);
      if (original) {
        assert.equal(this.isTransaction, true);
        exec.call(this, sql);
        assert.equal(this.isTransaction, false);
        committed = original;
        throw new Error('Fixture lost the committed Effect publication reply');
      }
    }
    return exec.call(this, sql);
  };
  try {
    await assert.rejects(run(), {code: 'RunStateObservationUnavailable'});
  } finally {DatabaseSync.prototype.exec = exec;}
  assert(committed);
  const failure = JSON.parse(readFileSync('approve.pending.json', 'utf8'));
  assert.equal(failure.pid, process.pid);
  assert.equal(failure.firstFailedStep, 'same Run explicit UPDATE completion');
  assert.equal(failure.code, 'RunStateObservationUnavailable');
  assert.equal(failure.cleanupCode, 'ClientCleanupPending');
  assert.deepEqual(failure.firstClose, {attempted: true, returned: false, state: 'threw'});
  writeFileSync(receiptPath, JSON.stringify({pid: process.pid, runId: handoff.runId,
    committed, file: target()}), {flag: 'wx', mode: 0o600});
  console.log(JSON.stringify({phase, pid: process.pid, status: 'publication-reply-lost',
    code: failure.code, cleanupCode: failure.cleanupCode, leaseExpires: claimedLeaseExpiry()}));
} else {
  const original = JSON.parse(readFileSync(receiptPath, 'utf8'));
  assert.notEqual(original.pid, process.pid);
  assert.equal(original.runId, handoff.runId);
  assert.deepEqual(durablePublication(), original.committed);
  assert.deepEqual(target(), original.file);
  await run();
  assert.deepEqual(durablePublication(), original.committed);
  assert.deepEqual(target(), original.file);
}
