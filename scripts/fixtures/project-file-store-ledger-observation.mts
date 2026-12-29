// Test-only, read-only observation of this fixture's fresh physical Ledger.
// No adapter import, receipt issuer, execution authority or database mutation.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {observeProjectEffectDependencies} from './project-effect-dependency-observation.mjs';
import {observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';

type Definition = Parameters<typeof observeProjectEffectDependencies>[1];
type OriginalReference = Definition & {namespaceId: string; authorityScopeCid: string};
type ProjectStoreRecord = {key: string; revision: number; body: Buffer};
type StoreAcknowledgment = {
  receipt_cid: string; version: string; backend_kind: string; operation_kind: string;
  run_definition_cid: string; canonical_request_cid: string; dispatch_entry_cid: string;
  effect_preview_cid: string; effect_member_preview_cid: string; row_preview_cid: string;
  publication_status: string; relative_path: string; overwrite: boolean;
  content_cid: string; content_byte_count: number; content_ref_cid: string;
  replacement_generation?: {device: string; inode: string; size: string};
  replacement_byte_count?: number; replacement_physical_sha256?: string; typed_outcome_cid: string;
};
type StoreReceipt = {
  receipt_cid: string; version: string; typed_outcome: {state: string; result?: object; error?: object};
  dispatch_entry_cid: string; effect_preview_cid: string; effect_member_preview_cid: string;
  row_preview_cid: string; response_kind: string; local_operation_receipt_cid: string;
  response_byte_count: number; response_physical_sha256: string; typed_outcome_cid: string;
};

// File reads use the captured lookup attempt chain, not the optional BigQuery
// Job-original table below. Inspect the SAME authenticated completed capture;
// the complete immutable snapshot also detects any cold-phase evidence change.
export async function observeProjectFileStoreSourceAcquisitions(stateDir: string, ref: Definition, maximumBytes: number) {
  const {summary, snapshot} = await observeProjectEffectDependencies(stateDir, ref, maximumBytes);
  const cid = /^sha256:[0-9a-f]{64}$/u;
  let receipts = 0, attempts = 0;
  for (const entry of snapshot.entries) {
    if (entry.kind !== 'acquisition_attempt_receipt') continue;
    const receipt = JSON.parse(entry.wire);
    assert.equal(receipt.version, 'actql-lookup-attempt-receipt/0.1');
    assert.equal(receipt.state, 'succeeded');
    assert.equal(receipt.self_cid, entry.cid);
    assert(Array.isArray(receipt.attempts));
    for (const attempt of receipt.attempts) {
      assert(attempt !== null && typeof attempt === 'object' && !Array.isArray(attempt));
      assert.equal(attempt.outcome, 'captured');
      for (const field of ['call_slot_cid', 'semantic_request_cid', 'raw_response_artifact_cid']) {
        assert.equal(typeof attempt[field], 'string');
        assert(cid.test(attempt[field]));
      }
      for (const field of ['batch_index', 'page_index']) {
        assert(Number.isSafeInteger(attempt[field]) && attempt[field] >= 0);
      }
      assert(Number.isSafeInteger(attempt.network_attempt) && attempt.network_attempt >= 1);
      assert(!Object.hasOwn(attempt, 'runtime_error_cid'));
    }
    receipts++;
    attempts += receipt.attempts.length;
    assert(Number.isSafeInteger(attempts));
  }
  for (const entry of snapshot.entries) Object.freeze(entry);
  for (const reference of snapshot.references) Object.freeze(reference);
  Object.freeze(snapshot.entries); Object.freeze(snapshot.references); Object.freeze(snapshot);
  return Object.freeze({summary: Object.freeze({receipts, attempts,
    capturedRunCid: snapshot.capturedRunCid, snapshotCid: summary.snapshotCid}), snapshot});
}

function observeCombinedProjectStore(stateDir: string) {
  const path = join(stateDir, 'state', 'client.sqlite3');
  const db = new DatabaseSync(path, {readOnly: true});
  try {
    const rows = (namespace: string): ProjectStoreRecord[] => db.prepare(
      'SELECT record_key, revision, body FROM actql_records WHERE namespace = ? ORDER BY record_key',
    ).all(namespace).map(row => ({
      key: String(row.record_key), revision: Number(row.revision), body: Buffer.from(row.body as Uint8Array),
    }));
    const runs = rows('client_runs');
    // Before the Run is accepted this fixture only has an empty journal.
    assert(runs.length <= 1);
    const owners = runs.map(row => {
      const retained = JSON.parse(row.body.toString('utf8'));
      return {key: row.key, request: JSON.parse(retained.request), definition: JSON.parse(retained.run_definition),
        material: retained.effect_material_originals};
    });
    return {owners, materialParts: rows('client_task_run_materials'),
      ledger: rows('client_effect_ledger_entries'), metadata: rows('client_effect_response_meta'),
      replacements: rows('client_effect_response_bytes'), receipts: rows('client_effect_row_receipt'),
      model: rows('client_model_call_scopes'), modelOriginals: rows('client_model_call_originals'),
      modelSettlements: rows('client_model_call_settlements')};
  } finally {db.close();}
}

export function observeProjectFileStoreSealedPayloadBytes(stateDir: string) {
  const database = new DatabaseSync(join(stateDir, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    return database.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.actual_bytes') AS size
      FROM actql_records WHERE namespace = 'publication_payload'
      AND json_extract(CAST(body AS TEXT), '$.state') = 'sealed'`).all().map(row => Number(row.size));
  } finally {
    database.close();
  }
}

export function observeProjectFileStoreInitialRecords(stateDir: string) {
  let database: DatabaseSync | undefined;
  try {
    database = new DatabaseSync(join(stateDir, 'state', 'client.sqlite3'), {readOnly: true, timeout: 100});
    // A fresh installation holds at most the single Run of this fixture.
    // Read its public identity and the saved phase counts in one SQLite cut.
    const records = database.prepare(`WITH originals AS (
      SELECT namespace, revision, body,
        CASE WHEN namespace = 'client_submitted_intents'
        THEN json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') END AS saved
      FROM actql_records WHERE namespace IN (
        'client_submitted_intents', 'client_runs', 'client_task_run_materials', 'captured_content',
        'effect_capture_custody', 'effect_preview_custody', 'effect_review_custody',
        'client_effect_ledger_entries', 'client_effect_response_meta', 'client_effect_row_receipt'
      )
    )
    SELECT namespace, COUNT(*) AS records, MAX(revision) AS revision,
      MAX(CASE WHEN namespace = 'client_runs'
        THEN json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id')
        END) AS runId,
      MAX(json_extract(saved, '$.run_id')) AS savedRunId,
      MAX(json_extract(saved, '$.status')) AS status,
      MAX(json_extract(saved, '$.control.physical_stop')) AS stop,
      MAX(json_extract(saved, '$.control.revision')) AS controlRevision,
      MAX(json_extract(saved, '$.result_available')) AS resultAvailable
      FROM originals GROUP BY namespace ORDER BY namespace`).all();
    const owner = records.find(record => record.namespace === 'client_runs');
    if (owner && (owner.records !== 1 || typeof owner.runId !== 'string' ||
      !/^sha256:[0-9a-f]{64}$/u.test(owner.runId))) return {available: false} as const;
    const submitted = records.find(record => record.namespace === 'client_submitted_intents');
    const saved = owner && submitted?.records === 1 && submitted.savedRunId === owner.runId &&
      typeof submitted.status === 'string' &&
      /^(preparing|running|waiting_checkpoint|resuming|needs_reconciliation|succeeded|failed|cancelled)$/u.test(submitted.status) &&
      (submitted.stop === 'confirmed' || submitted.stop === 'unknown') &&
      Number.isSafeInteger(submitted.controlRevision) &&
      (submitted.resultAvailable === 0 || submitted.resultAvailable === 1)
      ? {status: submitted.status, stop: submitted.stop,
        controlRevision: submitted.controlRevision, resultAvailable: submitted.resultAvailable === 1}
      : null;
    return {available: true as const,
      runId: owner?.runId ?? null,
      saved,
      counts: records.map(({namespace, records, revision}) => ({namespace, records, revision}))};
  } catch {
    return {available: false} as const;
  } finally {
    // A diagnostic handle failure must not replace the original start failure.
    try { database?.close(); } catch {}
  }
}

export function observeProjectFileStoreClaim(stateDir: string, ref: Definition) {
  const database = new DatabaseSync(join(stateDir, 'state', 'client.sqlite3'), {readOnly: true, timeout: 100});
  try {
    const row = database.prepare(`SELECT revision, CAST(body AS TEXT) AS wire,
      (SELECT count(*) FROM actql_records WHERE namespace = 'client_effect_ledger_entries'
        AND json_extract(CAST(body AS TEXT), '$.state') != 'prepared') AS dispatched,
      (SELECT count(*) FROM actql_records WHERE namespace IN ('client_effect_response_meta',
        'client_effect_response_bytes', 'client_effect_row_receipt', 'client_cancellable_save')) AS receipts
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(ref.runDefinitionCid);
    assert(row && typeof row.wire === 'string');
    const run = JSON.parse(row.wire);
    const checkpoint = JSON.parse(run.checkpoint);
    const lease = checkpoint.resume_intent && JSON.parse(checkpoint.resume_intent);
    return {runId: String(JSON.parse(run.run_definition).run_id), revision: Number(row.revision),
      resolution: checkpoint.resolution_cid as string | null,
      lease: lease ? {state: String(lease.state), generation: Number(lease.generation),
        expires: Number(lease.lease_expires_ms)} : undefined,
      dispatched: Number(row.dispatched), receipts: Number(row.receipts)};
  } finally {
    database.close();
  }
}

export function observeProjectFileStoreOpens(stateDir: string) {
  return observeLegacyModelDatabaseOpens(join(stateDir, 'state', 'client.sqlite3'));
}

export function assertCombinedProjectFileStore(stateDir: string) {
  assert(existsSync(join(stateDir, 'state', 'client.sqlite3')), 'The public Run uses the combined Journal');
  for (const old of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
    'publication/delivery-attempts.sqlite3', 'state/effects/ledger/effect-ledger.sqlite3']) {
    assert(!existsSync(join(stateDir, old)), `The retired database must not be created: ${old}`);
  }
}

export function assertProjectFileStoreNotAccepted(stateDir: string) {
  const {owners, ledger, receipts, metadata, replacements} = observeCombinedProjectStore(stateDir);
  for (const originals of [owners, ledger, receipts, metadata, replacements]) assert.equal(originals.length, 0);
}

export function observeProjectFileStoreAttempts(stateDir: string, ref: OriginalReference) {
  const combined = observeCombinedProjectStore(stateDir);
  assert.equal(combined.owners.length, 1);
  const [{key, request, definition, material}] = combined.owners;
  assert.equal(definition.run_definition_cid, ref.runDefinitionCid);
  assert.equal(definition.scope_id, ref.namespaceId);
  assert.equal(request.authority_scope_cid, ref.authorityScopeCid);
  const packet = JSON.parse(material);
  assert.equal(packet.run_definition_cid, ref.runDefinitionCid);
  assert.equal(packet.request_scope_cid, key);
  assert.equal(packet.materials_part_count, String(combined.materialParts.length));
  assert.equal(packet.materials_byte_count, String(combined.materialParts.reduce((total, row) => total + row.body.length, 0)));
  const materialCid = 'sha256:' + createHash('sha256').update(
    Buffer.concat(combined.materialParts.map(row => row.body))).digest('hex');
  assert.equal(packet.materials_cid, materialCid);
  assert.deepEqual(combined.model, []);
  assert.deepEqual(combined.modelOriginals, []);
  assert.deepEqual(combined.modelSettlements, []);
  return {request: {key, ...request, run_definition_cid: ref.runDefinitionCid, materialCid},
    sources: [], model: {resume_model_scopes: 0, resume_model_slots: 0, resume_model_attempts: 0}};
}

export async function observeProjectFileStoreLedger(stateDir: string, expectedFiles: readonly {path: string; body: string | Uint8Array}[],
  {beforeApproval = false, conflict = false} = {}) {
  const combined = observeCombinedProjectStore(stateDir);
  const ledger = combined.ledger.map(row => JSON.parse(row.body.toString('utf8')));
  const dispatch = ledger.filter(entry => entry.state === 'dispatching');
  const finished = ledger.filter(entry => entry.state === (conflict ? 'failed' : 'applied'));
  const expectedCount = beforeApproval ? 0 : expectedFiles.length;
  assert.equal(dispatch.length, expectedCount);
  assert.equal(finished.length, expectedCount);
  assert.equal(combined.metadata.length, expectedCount);
  assert.equal(combined.replacements.length, expectedCount);
  assert.equal(combined.receipts.length, expectedCount);
  const expected = new Map(expectedFiles.map(file => [file.path, Buffer.from(file.body)]));
  const members = new Set<string>();
  const paths: string[] = [];
  const receipts: {path: string; receipt: StoreReceipt; acknowledgment: StoreAcknowledgment}[] = [];
  for (const entry of finished) {
    const previous = dispatch.find(candidate => candidate.self_cid === entry.prior_entry_cid);
    assert(previous);
    assert.equal(entry.attempt_sequence, 1);
    assert.equal(previous.logical_item_locator_cid, entry.logical_item_locator_cid);
    assert.equal(previous.canonical_request_cid, entry.canonical_request_cid);
    const receiptRow = combined.receipts.find(row => row.key === entry.outcome_receipt_cid);
    const metadataRow = combined.metadata.find(row => row.key === previous.self_cid);
    const bodyRow = combined.replacements.find(row => row.key === previous.self_cid);
    assert(receiptRow && metadataRow && bodyRow);
    assert.equal(bodyRow.body.length, 0);
    const receipt: StoreReceipt = JSON.parse(receiptRow.body.toString('utf8'));
    const acknowledgment: StoreAcknowledgment = JSON.parse(metadataRow.body.toString('utf8'));
    assert.equal(receipt.version, 'actql-effect-row-outcome-receipt/0.1');
    assert.equal(receipt.receipt_cid, receiptRow.key);
    assert.deepEqual(receipt.typed_outcome, conflict ? {
      state: 'failed', error: {code: 'conflict', message: 'The destination already exists'},
    } : {state: 'applied', result: {}});
    assert.equal(receipt.dispatch_entry_cid, previous.self_cid);
    assert.equal(receipt.effect_preview_cid, entry.effect_preview_cid);
    assert.equal(receipt.response_kind, 'local_operation');
    assert.equal(receipt.local_operation_receipt_cid, acknowledgment.receipt_cid);
    assert.equal(receipt.response_byte_count, metadataRow.body.length);
    assert.equal(receipt.response_physical_sha256, createHash('sha256').update(metadataRow.body).digest('hex'));
    assert.deepEqual(Object.keys(receipt).sort(), [
      'dispatch_entry_cid', 'effect_member_preview_cid', 'effect_preview_cid', 'local_operation_receipt_cid',
      'receipt_cid', 'response_byte_count', 'response_kind', 'response_physical_sha256',
      'row_preview_cid', 'typed_outcome', 'typed_outcome_cid', 'version',
    ]);

    const path = acknowledgment.relative_path;
    const bytes = expected.get(path);
    assert(bytes);
    const digest = createHash('sha256').update(bytes).digest('hex');
    assert.equal(acknowledgment.version, 'actql-local-effect-operation-receipt/0.1');
    assert.equal(acknowledgment.backend_kind, 'local_file_store');
    assert.equal(acknowledgment.operation_kind, 'command');
    assert.equal(acknowledgment.publication_status, conflict ? 'conflict' : 'acknowledged');
    assert.equal(acknowledgment.overwrite, false);
    assert.equal(acknowledgment.run_definition_cid, combined.owners[0].definition.run_definition_cid);
    assert.equal(acknowledgment.canonical_request_cid, entry.canonical_request_cid);
    assert.equal(acknowledgment.dispatch_entry_cid, receipt.dispatch_entry_cid);
    assert.equal(acknowledgment.effect_preview_cid, receipt.effect_preview_cid);
    assert.equal(acknowledgment.effect_member_preview_cid, receipt.effect_member_preview_cid);
    assert.equal(acknowledgment.row_preview_cid, receipt.row_preview_cid);
    assert.equal(acknowledgment.typed_outcome_cid, receipt.typed_outcome_cid);
    assert.equal(acknowledgment.content_byte_count, bytes.length);
    assert.equal(acknowledgment.content_cid, 'sha256:' + digest);
    const generation = acknowledgment.replacement_generation;
    if (conflict) {
      assert.equal(acknowledgment.replacement_byte_count, undefined);
      assert.equal(acknowledgment.replacement_physical_sha256, undefined);
      assert.equal(generation, undefined);
    } else {
      assert.equal(acknowledgment.replacement_byte_count, bytes.length);
      assert.equal(acknowledgment.replacement_physical_sha256, digest);
      assert(generation);
      assert.match(generation.device, /^(?:0|[1-9][0-9]*)$/u);
      assert.match(generation.inode, /^[1-9][0-9]*$/u);
      assert.equal(generation.size, String(bytes.length));
    }
    members.add(receipt.effect_member_preview_cid);
    paths.push(path);
    receipts.push({path, receipt, acknowledgment});
  }
  if (!beforeApproval) {
    assert.deepEqual(paths.sort(), [...expected.keys()].sort());
  }
  return {successfulStores: conflict ? 0 : dispatch.length, memberPreviews: members.size,
    receipts: receipts.sort((a, b) => a.path.localeCompare(b.path)), snapshot: {
    dispatch, finished,
    receipts: combined.receipts.map(row => row.body.toString('utf8')),
    acknowledgments: combined.metadata.map(row => row.body.toString('utf8')),
  }};
}
