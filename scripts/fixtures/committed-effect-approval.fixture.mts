import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {readFile, unlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {isDeepStrictEqual} from 'node:util';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../../adapters/store-local/local-sqlite-format.generated.mjs';

export function readApprovalWork(db: DatabaseSync) {
  return db.prepare(`
    SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
    WHERE namespace IN ('client_run_execution_decisions', 'client_model_call_originals',
      'client_model_call_scopes', 'client_model_call_settlements', 'client_effect_ledger_entries', 'client_effect_row_receipt', 'public_index')
    ORDER BY namespace, record_key
  `).all();
}

// The two Tasks have identical scores. A later call must not replace any
// earlier Entry or settlement, even when the total send count is unchanged.
export function assertModelCallHistory(work: ReturnType<typeof readApprovalWork>, count: number,
  prior: ReturnType<typeof readApprovalWork> = []) {
  for (const namespace of ['client_model_call_originals', 'client_model_call_settlements']) {
    const records = work.filter(row => row.namespace === namespace);
    assert.equal(records.length, count, namespace);
    for (const entry of prior.filter(row => row.namespace === namespace)) {
      assert(isDeepStrictEqual(records.find(row => row.record_key === entry.record_key), entry),
        namespace + ': original signed Model work changed');
    }
  }
}

export function assertOriginalModelScopeIndex(runDefinitionCid: string,
  before: ReturnType<typeof readApprovalWork>, after: ReturnType<typeof readApprovalWork>) {
  const selected = (work: ReturnType<typeof readApprovalWork>) => work.filter(row =>
    row.namespace === 'client_model_call_scopes' && row.record_key === runDefinitionCid);
  const original = selected(before);
  assert.equal(original.length, 1, 'The original Run has one saved Model input index');
  assert(typeof original[0].body === 'string' && original[0].body.length > 0);
  assert.deepEqual(selected(after), original, 'Observing the original Run preserves its Model input index');
}

export const committedEffectApprovalExit = 77;

// Install in the disposable Host child before sending the signed answer.
// The fixed Journal has committed the chosen Run's answer, but its resume
// intent has not been claimed when this SQLite call returns to the Host.
export function stopAfterCommittedEffectApproval(directory: string, runDefinitionCid: string, onCommit?: () => void) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function (sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    const saved = readEffectCheckpoint(this, runDefinitionCid);
    if (saved === undefined) return result;
    if (saved.resolution_cid == null) return result;
    assert.match(saved.resolution_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(typeof saved.verified_wire, 'string');
    assert.deepEqual(JSON.parse(saved.resume_intent), {
      claimant: '', generation: '0', lease_expires_ms: '0', state: 'pending',
    });
    onCommit?.();
    process.exit(committedEffectApprovalExit);
  };
}

function readEffectCheckpoint(database: DatabaseSync, runDefinitionCid: string) {
  const row = database.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(runDefinitionCid);
  if (typeof row?.wire !== 'string') return undefined;
  const {checkpoint} = JSON.parse(row.wire);
  return typeof checkpoint === 'string' ? JSON.parse(checkpoint) : undefined;
}

function readEffectReceipts(database: DatabaseSync, runDefinitionCid: string, runKey: string | null = null) {
  return database.prepare(`SELECT receipt.record_key, receipt.revision, receipt.body
    FROM actql_records AS receipt
    JOIN actql_records AS entry ON entry.namespace = 'client_effect_ledger_entries'
      AND json_extract(CAST(entry.body AS TEXT), '$.self_cid') = json_extract(CAST(receipt.body AS TEXT), '$.dispatch_entry_cid')
    JOIN actql_records AS run ON run.namespace = 'client_runs'
      AND run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
    WHERE receipt.namespace = 'client_effect_row_receipt'
      AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
      AND (? IS NULL OR run.record_key = ?)
    ORDER BY receipt.record_key`).all(runDefinitionCid, runKey, runKey);
}

function observeJournal<T>(directory: string, read: (database: DatabaseSync) => T) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return read(database);
  } finally {
    database.close();
  }
}

export function readCommittedEffectReceipts(directory: string, runDefinitionCid: string) {
  return observeJournal(directory, db => readEffectReceipts(db, runDefinitionCid));
}

export function readModelApprovalSourceReservations(directory: string, checkpointCid: string) {
  return observeJournal(directory, db => modelApprovalSourceReservations(db, checkpointCid));
}

function modelApprovalSourceReservations(db: DatabaseSync, checkpointCid: string) {
  return db.prepare(`
    SELECT original.record_key AS key, length(original.body) AS heldBytes,
      capacity.reserved_bytes AS reservedBytes, capacity.reserved_objects AS reservedObjects
    FROM actql_records AS original
    LEFT JOIN actql_capacity AS capacity ON capacity.namespace = 'publication_payload'
      AND capacity.reservation_key = 'model-checkpoint:' || original.record_key
    WHERE original.namespace = 'model_evidence_custody' AND original.record_key GLOB ?
    UNION ALL
    SELECT substr(capacity.reservation_key, length('model-checkpoint:') + 1), NULL,
      capacity.reserved_bytes, capacity.reserved_objects
    FROM actql_capacity AS capacity
    WHERE capacity.namespace = 'publication_payload' AND capacity.reservation_key GLOB ?
      AND NOT EXISTS (SELECT 1 FROM actql_records AS original
        WHERE original.namespace = 'model_evidence_custody'
          AND capacity.reservation_key = 'model-checkpoint:' || original.record_key)
    ORDER BY key
  `).all(checkpointCid + '/source/*', 'model-checkpoint:' + checkpointCid + '/source/*');
}

export function assertModelApprovalSourceReservations(directory: string, checkpointCid: string, count: number) {
  const reservations = readModelApprovalSourceReservations(directory, checkpointCid);
  assert.deepEqual(reservations.map(row => row.key),
    Array.from({length: count}, (_, index) => checkpointCid + '/source/' + index));
  for (const {heldBytes, reservedBytes, reservedObjects} of reservations) {
    assert.equal(reservedObjects, 1);
    assert(typeof heldBytes === 'number' && heldBytes > 0);
    assert.equal(reservedBytes, heldBytes);
  }
  return reservations;
}

export function observeModelApprovalSourceRetirement(directory: string, checkpointCid: string,
  runDefinitionCid: string, phase: 'cli-cold' | 'sdk-resumed' | 'sdk-cold') {
  return observeJournal(directory, db => {
    db.exec('BEGIN');
    try {
      const rows = modelApprovalSourceReservations(db, checkpointCid);
      const run = db.prepare(`SELECT revision, json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
        FROM actql_records WHERE namespace = 'client_runs'
          AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
        .get(runDefinitionCid);
      const submission = db.prepare(`SELECT
          json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS state
        FROM actql_records WHERE namespace = 'client_submitted_intents'
          AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.run_definition_cid') = ?`)
        .get(runDefinitionCid);
      const checkpoint = typeof run?.checkpoint === 'string' ? JSON.parse(run.checkpoint) : undefined;
      const artifact = typeof checkpoint?.checkpoint === 'string' ? JSON.parse(checkpoint.checkpoint) : undefined;
      const match = artifact?.checkpoint_cid === checkpointCid;
      const intent = match && typeof checkpoint?.resume_intent === 'string' ? JSON.parse(checkpoint.resume_intent) : undefined;
      const checkpointState = match && typeof checkpoint?.state === 'string' ? JSON.parse(checkpoint.state) : undefined;
      const saved = typeof submission?.state === 'string' ? JSON.parse(submission.state) : undefined;
      console.log('packed mixed Model Source retirement ' + JSON.stringify({phase, checkpointCid,
        runRowRevision: run?.revision, exactActiveCheckpoint: match, signed: match && typeof checkpoint?.verified_wire === 'string',
        checkpointStatus: checkpointState?.status, resumeIntent: intent?.state, savedStatus: saved?.status,
        savedControlRevision: saved?.control?.revision, physicalStop: saved?.control?.physical_stop,
        entries: rows.map(({key, heldBytes, reservedBytes, reservedObjects}) => {
          assert(typeof key === 'string');
          return {slot: key.slice(checkpointCid.length + '/source/'.length), heldBytes, reservedBytes, reservedObjects};
        }),
      }));
      return rows;
    } finally {
      db.exec('ROLLBACK');
    }
  });
}

const custodyKinds = ['capture', 'preview', 'checkpoint', 'continuation'] as const;

function effectHoldings(db: DatabaseSync) {
  const select = db.prepare('SELECT record_key FROM actql_records WHERE namespace = ?');
  return new Map(custodyKinds.map(kind => [kind, new Set(select.all('effect_' + kind + '_custody')
    .map(row => String(row.record_key)))]));
}

// Only one submission runs between these observations in the isolated
// installation. Identify its new Preview without asking for permission to
// disclose the Review, then follow the exact four keys through cold reopen.
export function observeEffectRetirement(directory: string) {
  const prior = observeJournal(directory, effectHoldings);
  return (runDefinitionCid: string, runId: string, checkpointCid: string) => {
    const original = observeJournal(directory, db => {
      const saved = readEffectCheckpoint(db, runDefinitionCid);
      const checkpoint = JSON.parse(saved.checkpoint);
      assert.equal(checkpoint.run_id, runId);
      assert.equal(checkpoint.checkpoint_cid, checkpointCid);
      assert.equal(saved.resolution_cid, null);
      const current = effectHoldings(db);
      const keys = custodyKinds.map(kind => {
        const added = [...current.get(kind)!].filter(key => !prior.get(kind)!.has(key));
        assert.equal(added.length, 1, kind);
        const [key] = added;
        if (kind === 'checkpoint' || kind === 'continuation') assert.equal(key, checkpointCid);
        const namespace = 'effect_' + kind + '_custody', reservation = 'effect-' + kind + ':' + key;
        const record = db.prepare('SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?')
          .get(namespace, key);
        assert(record?.body instanceof Uint8Array, kind);
        const sealed = JSON.parse(Buffer.from(record.body).toString('utf8'));
        assert.equal(sealed.version, 'actql-private-publication-evidence/0.1');
        for (const field of ['nonce', 'tag', 'ciphertext']) {
          assert(Buffer.from(sealed[field], 'base64').length > 0, kind);
        }
        const capacity = db.prepare(`SELECT reserved_bytes, reserved_objects FROM actql_capacity
          WHERE namespace = 'publication_payload' AND reservation_key = ?`).get(reservation);
        assert.equal(capacity?.reserved_bytes, record.body.byteLength, kind);
        assert.equal(capacity?.reserved_objects, 1, kind);
        return {namespace, key, reservation};
      });
      return {keys, previewCid: checkpoint.required_artifact.artifact_cid, reviewCid: checkpoint.review_projection_cid};
    });
    return (expected: 'succeeded' | 'failed' | 'cancelled') => observeJournal(directory, db => {
      const saved = readEffectCheckpoint(db, runDefinitionCid);
      assert.equal(JSON.parse(saved.state).status, expected);
      const {resolution} = JSON.parse(saved.verified_wire);
      assert.equal(resolution.decision, 'approved');
      assert.equal(resolution.run_definition_cid, runDefinitionCid);
      assert.equal(resolution.run_id, runId);
      assert.equal(resolution.checkpoint_cid, checkpointCid);
      assert.equal(resolution.review_projection_cid, original.reviewCid);
      assert.equal(resolution.required_artifact_cid, original.previewCid);
      assert.equal(resolution.resolution_cid, saved.resolution_cid);
      assert(resolution.proof);
      if (expected !== 'succeeded') assert.equal(readEffectReceipts(db, runDefinitionCid).length, 0);
      for (const {namespace, key, reservation} of original.keys) {
        assert.equal(db.prepare('SELECT 1 FROM actql_records WHERE namespace = ? AND record_key = ?')
          .get(namespace, key), undefined, namespace);
        assert.equal(db.prepare(`SELECT 1 FROM actql_capacity
          WHERE namespace = 'publication_payload' AND reservation_key = ?`).get(reservation), undefined, reservation);
      }
    });
  };
}

// Only report closed labels and counts for the failed child’s own Run.
// A receipt proves an outcome, not physical stop or Result publication.
export function targetResumeEvidence(directory: string, ref: {
  namespaceId: string; authorityScopeCid: string; runDefinitionCid: string;
}) {
  const {namespaceId, authorityScopeCid, runDefinitionCid} = ref;
  return observeJournal(directory, db => {
    const run = db.prepare(`SELECT record_key, revision,
        json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.scope_id') = ?
        AND json_extract(json_extract(CAST(body AS TEXT), '$.request'), '$.authority_scope_cid') = ?
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(namespaceId, authorityScopeCid, runDefinitionCid);
    if (typeof run?.record_key !== 'string' || typeof run.checkpoint !== 'string') return {checkpoint: false};
    const saved = JSON.parse(run.checkpoint);
    const checkpoint = JSON.parse(saved.checkpoint);
    if (checkpoint.run_definition_cid !== runDefinitionCid) return {checkpoint: false};
    const state = JSON.parse(saved.state);
    const claim = JSON.parse(saved.resume_intent) ?? {};
    const receipts = readEffectReceipts(db, runDefinitionCid, run.record_key);
    const committed = db.prepare(`SELECT count(*) AS rows FROM actql_records WHERE namespace = 'public_index'
      AND json_extract(CAST(body AS TEXT), '$[0]') = 'committed-publication-head-v1'
      AND json_extract(CAST(body AS TEXT), '$[1][0]') = ?
      AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
      AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).get(namespaceId, authorityScopeCid, runDefinitionCid);
    const prepared = db.prepare(`SELECT count(*) AS rows FROM actql_records AS p
      JOIN actql_records AS r ON r.namespace = 'publication_contract'
        AND r.record_key = json_extract(CAST(p.body AS TEXT), '$[1]')
      WHERE p.namespace = 'prepared_publication_index'
        AND json_extract(CAST(p.body AS TEXT), '$[0]') = 'actql-native-prepared-file-publication/0.1'
        AND json_extract(CAST(r.body AS TEXT), '$.namespace_id') = ?
        AND json_extract(CAST(r.body AS TEXT), '$.authority_scope_cid') = ?
        AND json_extract(CAST(r.body AS TEXT), '$.run_definition_cid') = ?`).get(namespaceId, authorityScopeCid, runDefinitionCid);
    return {
      checkpoint: true,
      revision: run.revision,
      preparedIndex: prepared?.rows,
      committedHead: committed?.rows,
      claimGeneration: typeof claim.generation === 'string' ? claim.generation : null,
      claimLiveAtObservation: Number(claim.lease_expires_ms) > Date.now(),
      signed: typeof saved.verified_wire === 'string',
      claimed: claim.state === 'claimed', resuming: state.status === 'resuming',
      resultAvailable: state.result_available === true,
      stop: state.control?.physical_stop === 'confirmed' ? 'confirmed'
        : state.control?.physical_stop === 'unknown' ? 'unknown' : 'unobserved',
      receipts: receipts.length,
      applied: receipts.filter(({body}) => body instanceof Uint8Array &&
        JSON.parse(Buffer.from(body).toString('utf8')).typed_outcome.state === 'applied').length,
    };
  });
}

function pendingResponses(database: DatabaseSync) {
  return database.prepare(`SELECT json_extract(CAST(run.body AS TEXT), '$.checkpoint') AS checkpoint,
      meta.record_key AS dispatch, CAST(meta.body AS TEXT) AS metadata, length(raw.body) AS bytes
    FROM actql_records AS run
    JOIN actql_records AS entry ON entry.namespace = 'client_effect_ledger_entries'
      AND run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
    JOIN actql_records AS meta ON meta.namespace = 'client_effect_response_meta'
      AND meta.record_key = json_extract(CAST(entry.body AS TEXT), '$.self_cid')
    JOIN actql_records AS raw ON raw.namespace = 'client_effect_response_bytes'
      AND raw.record_key = run.record_key || '/' || substr(CAST(meta.body AS TEXT), -64)
    WHERE run.namespace = 'client_runs'
      AND json_extract(CAST(entry.body AS TEXT), '$.state') = 'dispatching'
      AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
      AND NOT EXISTS (SELECT 1 FROM actql_records AS receipt WHERE receipt.namespace = 'client_effect_row_receipt'
        AND json_extract(CAST(receipt.body AS TEXT), '$.dispatch_entry_cid') = meta.record_key)`);
}

export function readPendingEffectResponses(directory: string, runDefinitionCid: string) {
  return observeJournal(directory, db => pendingResponses(db).all(runDefinitionCid));
}

// Select only the physical response COMMIT before the original dispatch has
// a receipt. The new process receives the original lease expiry as its clock input.
export function stopAfterCommittedEffectResponse(directory: string, runDefinitionCid: string, leaseMark: string,
  priorReceipts?: number) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    const row = pendingResponses(this).get(runDefinitionCid);
    if (row === undefined) return result;
    if (priorReceipts !== undefined && readEffectReceipts(this, runDefinitionCid).length !== priorReceipts) return result;
    assert(typeof row.checkpoint === 'string');
    const {resume_intent: intent} = JSON.parse(row.checkpoint);
    const resume = JSON.parse(intent);
    assert.equal(resume.state, 'claimed');
    const expiry = Number(resume.lease_expires_ms);
    assert.ok(Number.isSafeInteger(expiry) && expiry > Date.now());
    writeFileSync(leaseMark, String(expiry), {flag: 'wx', mode: 0o600});
    process.exit(committedEffectApprovalExit);
  };
}

// Stop the disposable process after the first row's typed receipt reaches
// the original Journal. The next process receives the exact lease expiry.
export function stopAfterCommittedEffectReceipt(directory: string, runDefinitionCid: string, leaseMark: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    const receipts = readEffectReceipts(this, runDefinitionCid);
    if (receipts.length === 0) return result;
    assert.equal(receipts.length, 1);
    const outcome = JSON.parse(Buffer.from(receipts[0]!.body as Uint8Array).toString('utf8'));
    assert.equal(outcome.typed_outcome.state, 'applied');
    const checkpoint = readEffectCheckpoint(this, runDefinitionCid);
    assert.ok(checkpoint);
    const {resume_intent: intent} = checkpoint;
    const resume = JSON.parse(intent);
    assert.equal(resume.state, 'claimed');
    const expiry = Number(resume.lease_expires_ms);
    assert.ok(Number.isSafeInteger(expiry) && expiry > Date.now());
    writeFileSync(leaseMark, String(expiry), {flag: 'wx', mode: 0o600});
    process.exit(committedEffectApprovalExit);
  };
}

// Fault injection selects the single sealed upstream Result owned by this Run.
export async function damageRetainedEffectResult(directory: string, runDefinitionCid: string, damage: 'missing' | 'altered') {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  let owner: string;
  try {
    const rows = database.prepare(`SELECT record_key FROM actql_records
      WHERE namespace = 'effect_result_payload_owner' AND json_extract(CAST(body AS TEXT), '$[1]') = ?`).all(runDefinitionCid);
    assert.equal(rows.length, 1);
    owner = String(rows[0]!.record_key);
    assert.match(owner, /^sha256:[a-f0-9]{64}$/u);
  } finally {database.close();}
  const file = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory, 'payload-' + owner.slice(7));
  if (damage === 'missing') {
    await unlink(file);
    return;
  }
  const body = await readFile(file);
  assert.ok(body.length > 0);
  body[body.length - 1]! ^= 1;
  await writeFile(file, body);
}
