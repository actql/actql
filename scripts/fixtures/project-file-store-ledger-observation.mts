// Test-only, read-only observation of this fixture's fresh physical Ledger.
// No adapter import, receipt issuer, execution authority or database mutation.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync} from 'node:fs';
import {access} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {observeProjectEffectDependencies} from './project-effect-dependency-observation.mjs';
import {observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';

type Definition = Parameters<typeof observeProjectEffectDependencies>[1];
type OriginalReference = Definition & {namespaceId: string; authorityScopeCid: string};
type LedgerEntry = {logical_item_locator_cid: string; entry_cid: string; revision: number; entry_json: string};
type LedgerHead = {logical_item_locator_cid: string; logical_request_scope_cid: string;
  revision: number; entry_cid: string};
type LedgerResponse = {logical_item_locator_cid: string; dispatch_entry_cid: string; logical_request_scope_cid: string;
  status_code: number; response_bytes: {hex: string}; physical_sha256: string};
type LedgerOutcome = {dispatch_entry_cid: string; logical_item_locator_cid: string; response_physical_sha256: string;
  outcome_cid: string; outcome_json: string};
type LedgerSnapshot = {effect_ledger_entries: LedgerEntry[]; effect_ledger_heads: LedgerHead[];
  effect_ledger_responses: LedgerResponse[]; effect_ledger_batch_responses: unknown[];
  effect_ledger_batch_members: unknown[]; effect_ledger_outcomes: LedgerOutcome[]};
type ProjectStoreRecord = {key: string; revision: number; body: Buffer};
type StoreReply = {action: string; bytes: number; path: string; request_cid: string};
type StoreReceipt = {version: string; typed_outcome: {state: string}; dispatch_entry_cid: string;
  effect_preview_cid: string; effect_member_preview_cid: string; credential_use_cid: string;
  http_status_code: number; response_byte_count: number; response_physical_sha256: string};

const tables = ['effect_ledger_entries', 'effect_ledger_heads',
  'effect_ledger_responses', 'effect_ledger_batch_responses',
  'effect_ledger_batch_members', 'effect_ledger_outcomes'];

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
  if (!existsSync(path)) return undefined;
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
      model: rows('client_model_call_scopes')};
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
  if (combined !== undefined) {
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
    return {request: {key, ...request, run_definition_cid: ref.runDefinitionCid, materialCid},
      sources: [], model: {resume_model_scopes: 0, resume_model_slots: 0, resume_model_attempts: 0}};
  }
  const requests = new DatabaseSync(join(stateDir, 'requests', 'client-requests.sqlite3'), {readOnly: true});
  let request, sources;
  try {
    const key = [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid];
    request = requests.prepare(`SELECT namespace_id, authority_scope_cid, run_definition_cid,
      caller_request_id, logical_request_scope_cid, intent_fingerprint_cid, program_definition_cid,
      parameter_values_cid, caller_input_intent_cid, dispatch_reserved, physical_start_reserved
      FROM client_requests WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`).get(...key);
    assert(request, 'The SAME admitted original request must remain present');
    sources = requests.prepare(`SELECT stage, input_index, task, source_attempt_id,
      run_invocation_cid, dispatch_request_cid, original_wire FROM client_source_operation_originals
      WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?
      ORDER BY stage, input_index, task`).all(...key);
  } finally {requests.close();}
  const checkpoints = new DatabaseSync(join(stateDir, 'checkpoints', 'journal', 'checkpoint-journal.sqlite3'),
    {readOnly: true});
  let model;
  try {
    // Neither authored File case contains INFER. This fresh one-Run app must
    // have no Model scope, slot or attempt; read/delivery audit rows may grow.
    model = Object.fromEntries(['resume_model_scopes', 'resume_model_slots', 'resume_model_attempts']
      .map(table => [table, checkpoints.prepare(`SELECT COUNT(*) AS count FROM ${table}`).get()!.count]));
    assert.deepEqual(model, {resume_model_scopes: 0, resume_model_slots: 0, resume_model_attempts: 0});
  } finally {checkpoints.close();}
  return {request: {...request}, sources: sources.map(row => ({...row})), model};
}

export async function observeProjectFileStoreLedger(stateDir: string, expectedFiles: readonly {path: string; body: string | Uint8Array}[],
  {beforeApproval = false} = {}) {
  const combined = observeCombinedProjectStore(stateDir);
  if (combined !== undefined) {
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
  const path = join(stateDir, 'state', 'effects', 'ledger', 'effect-ledger.sqlite3');
  try {await access(path);} catch (error) {
    if (beforeApproval && (error as NodeJS.ErrnoException).code === 'ENOENT') return {successfulStores: 0};
    throw error;
  }
  const database = new DatabaseSync(path, {readOnly: true});
  let snapshot: LedgerSnapshot;
  try {
    snapshot = Object.fromEntries(tables.map(table => [table,
      database.prepare(`SELECT * FROM ${table}`).all().map(row =>
        Object.fromEntries(Object.entries(row).map(([key, value]) =>
          [key, value instanceof Uint8Array ? {hex: Buffer.from(value).toString('hex')} : value])))
        .sort((a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b)))])) as unknown as LedgerSnapshot;
  } finally {database.close();}
  const responses = snapshot.effect_ledger_responses;
  assert.equal(snapshot.effect_ledger_batch_responses.length, 0);
  assert.equal(snapshot.effect_ledger_batch_members.length, 0);
  if (beforeApproval) {
    assert.equal(responses.length, 0);
    assert.equal(snapshot.effect_ledger_outcomes.length, 0);
    return {successfulStores: 0};
  }
  assert.equal(responses.length, expectedFiles.length);
  assert.equal(snapshot.effect_ledger_heads.length, expectedFiles.length);
  assert.equal(snapshot.effect_ledger_outcomes.length, expectedFiles.length);
  assert.equal(new Set(snapshot.effect_ledger_entries.map(row => row.logical_item_locator_cid)).size,
    expectedFiles.length);
  const expected = new Map(expectedFiles.map(file => [file.path, Buffer.byteLength(file.body)]));
  const paths: string[] = [], members = new Set<string>(), receipts: {path: string; receipt: StoreReceipt}[] = [];
  for (const response of responses) {
    assert.equal(response.status_code, 200);
    const value: StoreReply = JSON.parse(Buffer.from(response.response_bytes.hex, 'hex').toString('utf8'));
    assert.deepEqual(Object.keys(value).sort(), ['action', 'bytes', 'path', 'request_cid']);
    assert.equal(value.action, 'stored'); assert(expected.has(value.path));
    assert.equal(value.bytes, expected.get(value.path)); paths.push(value.path);
    const history = snapshot.effect_ledger_entries.filter(row =>
      row.logical_item_locator_cid === response.logical_item_locator_cid);
    const dispatch = history.filter(row => JSON.parse(row.entry_json).state === 'dispatching');
    assert.equal(dispatch.length, 1, 'Exactly one durable dispatch per original file');
    assert.equal(dispatch[0].entry_cid, response.dispatch_entry_cid);
    const head = snapshot.effect_ledger_heads.find(row =>
      row.logical_item_locator_cid === response.logical_item_locator_cid)!;
    const terminal = history.find(row => row.entry_cid === head.entry_cid)!;
    assert.equal(terminal.revision, Math.max(...history.map(row => row.revision)));
    assert.equal(head.revision, terminal.revision);
    const entry = JSON.parse(terminal.entry_json);
    assert.equal(entry.state, 'applied'); assert.equal(entry.attempt_sequence, 1);
    assert.equal(entry.canonical_request_cid, value.request_cid);
    assert.equal(head.logical_request_scope_cid, response.logical_request_scope_cid);
    const outcome = snapshot.effect_ledger_outcomes.find(row =>
      row.dispatch_entry_cid === response.dispatch_entry_cid)!;
    assert.equal(outcome.logical_item_locator_cid, response.logical_item_locator_cid);
    assert.equal(outcome.response_physical_sha256, response.physical_sha256);
    assert.equal(outcome.outcome_cid, entry.outcome_receipt_cid);
    const receipt: StoreReceipt = JSON.parse(outcome.outcome_json);
    assert.equal(receipt.version, 'actql-effect-row-outcome-receipt/0.1');
    assert.equal(receipt.typed_outcome.state, 'applied');
    assert.equal(receipt.dispatch_entry_cid, response.dispatch_entry_cid);
    assert.equal(receipt.effect_preview_cid, entry.effect_preview_cid);
    members.add(receipt.effect_member_preview_cid);
    receipts.push({path: value.path, receipt});
  }
  assert.deepEqual(paths.sort(), [...expected.keys()].sort());
  return {successfulStores: paths.length, memberPreviews: members.size,
    receipts: receipts.sort((a, b) => a.path.localeCompare(b.path)), snapshot};
}
