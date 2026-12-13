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
type StoreReply = {action: string; bytes: number; path: string; request_cid: string};
type StoreReceipt = {version: string; typed_outcome: {state: string}; dispatch_entry_cid: string;
  effect_preview_cid: string; effect_member_preview_cid: string; credential_use_cid: string;
  http_status_code: number; response_byte_count: number; response_physical_sha256: string};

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
  {beforeApproval = false} = {}) {
  const combined = observeCombinedProjectStore(stateDir);
  const ledger = combined.ledger.map(row => JSON.parse(row.body.toString('utf8')));
  const dispatch = ledger.filter(entry => entry.state === 'dispatching');
  const finished = ledger.filter(entry => entry.state === 'applied');
  const expectedCount = beforeApproval ? 0 : expectedFiles.length;
  assert.equal(dispatch.length, expectedCount);
  assert.equal(finished.length, expectedCount);
  assert.equal(combined.metadata.length, expectedCount);
  assert.equal(combined.replacements.length, expectedCount);
  assert.equal(combined.receipts.length, expectedCount);
  const expected = new Map(expectedFiles.map(file => [file.path, Buffer.byteLength(file.body)]));
  const members = new Set<string>();
  const paths: string[] = [];
  const receipts: {path: string; receipt: StoreReceipt}[] = [];
  for (const entry of finished) {
    const previous = dispatch.find(candidate => candidate.self_cid === entry.prior_entry_cid);
    assert(previous);
    assert.equal(entry.attempt_sequence, 1);
    assert.equal(previous.logical_item_locator_cid, entry.logical_item_locator_cid);
    assert.equal(previous.canonical_request_cid, entry.canonical_request_cid);
    const receiptRow: ProjectStoreRecord | undefined =
      combined.receipts.find(row => row.key === entry.outcome_receipt_cid);
    const metadataRow: ProjectStoreRecord | undefined =
      combined.metadata.find(row => row.key === previous.self_cid);
    assert(receiptRow && metadataRow);
    assert.equal(metadataRow.body.length, 140);
    const [credentialUseCid, status, digest, ...extra]: string[] = metadataRow.body.toString('utf8').split('\n');
    assert.deepEqual(extra, []);
    assert.match(digest, /^[0-9a-f]{64}$/u);
    assert.equal(status, '200');
    const bodyKey: string = combined.owners[0].key + '/' + digest;
    const replacement: ProjectStoreRecord | undefined =
      combined.replacements.find(row => row.key === bodyKey);
    assert(replacement);
    const receipt: StoreReceipt = JSON.parse(receiptRow.body.toString('utf8'));
    assert.equal(receipt.version, 'actql-effect-row-outcome-receipt/0.1');
    assert.equal(receipt.typed_outcome.state, 'applied');
    assert.equal(receipt.dispatch_entry_cid, previous.self_cid);
    assert.equal(receipt.effect_preview_cid, entry.effect_preview_cid);
    assert.equal(receipt.credential_use_cid, credentialUseCid);
    assert.equal(receipt.http_status_code, 200);
    assert.equal(receipt.response_byte_count, replacement.body.length);
    assert.equal(receipt.response_physical_sha256, digest);
    assert.equal(createHash('sha256').update(replacement.body).digest('hex'), digest);
    const value: StoreReply = JSON.parse(replacement.body.toString('utf8'));
    assert.deepEqual(Object.keys(value).sort(), ['action', 'bytes', 'path', 'request_cid']);
    assert.equal(value.action, 'stored'); assert(expected.has(value.path));
    assert.equal(value.bytes, expected.get(value.path));
    assert.equal(value.request_cid, entry.canonical_request_cid);
    members.add(receipt.effect_member_preview_cid);
    paths.push(value.path); receipts.push({path: value.path, receipt});
  }
  if (!beforeApproval) {
    assert.deepEqual(paths.sort(), [...expected.keys()].sort());
  }
  return {successfulStores: dispatch.length, memberPreviews: members.size,
    receipts: receipts.sort((a, b) => a.path.localeCompare(b.path)), snapshot: {
    dispatch, finished,
    receipts: combined.receipts.map(row => row.body.toString('utf8')),
  }};
}
