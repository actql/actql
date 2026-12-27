import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {access} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

export const modelJournalPath = '.state/state/client.sqlite3';
const legacyDatabase = /(?:^|[/\\])(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u;
const legacyPaths = ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
  'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3',
  'checkpoints/private-store/delivery-attempts.sqlite3'];
const parse = (body: unknown) => {
  assert(body instanceof Uint8Array);
  return JSON.parse(Buffer.from(body).toString('utf8'));
};
const digest = (bytes: unknown) => {
  assert(bytes instanceof Uint8Array);
  return `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
};

// An observation may bind the original row across processes without opening
// the private evidence or assuming a Store representation.
export function requireModelEvidenceRecord(database: DatabaseSync, holding: string, maximumBytes = 1_398_272) {
  assert.match(holding, /^sha256:[0-9a-f]{64}$/u);
  const row = database.prepare(`SELECT revision,
      CASE WHEN typeof(body) = 'blob' AND length(body) BETWEEN 1 AND ? THEN body END AS body
    FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?`).get(maximumBytes, holding);
  assert(row?.revision === 0 && row.body instanceof Uint8Array && row.body.byteLength > 0,
    `Missing original Model evidence holding ${holding}`);
  return {cid: digest(row.body), byteCount: row.body.byteLength};
}

export async function assertNoLegacyModelDatabases(root = '.state') {
  for (const path of legacyPaths) {
    await assert.rejects(access(join(root, path)), {code: 'ENOENT'});
  }
}

export function observeLegacyModelDatabaseOpens(expectedCombinedPath?: string) {
  const sqlite = process.getBuiltinModule('node:sqlite') as {DatabaseSync: typeof DatabaseSync};
  const Original = sqlite.DatabaseSync;
  const opened = new Set<string>();
  const combined = new Set<string>();
  function record(path: string | null) {
    if (path === null) return;
    if (legacyDatabase.test(path)) opened.add(path);
    if (/(?:^|[/\\])state[/\\]client\.sqlite3$/u.test(path)) combined.add(path);
  }
  sqlite.DatabaseSync = class TrackedModelDatabase extends Original {
    constructor(...args: ConstructorParameters<typeof DatabaseSync>) {
      record(args[0] instanceof URL ? fileURLToPath(args[0]) : String(args[0]));
      super(...args);
    }
  };
  syncBuiltinESMExports();
  const {open, prepare} = Original.prototype;
  if (expectedCombinedPath !== undefined) {
    // The packaged Host checks that node:sqlite resolves to the original
    // builtin. Observe actual connections without redirecting its imports.
    Original.prototype.open = function() {
      open.call(this);
      record(this.location());
    };
    Original.prototype.prepare = function(sql) {
      record(this.location());
      return prepare.call(this, sql);
    };
  }
  return () => {
    if (expectedCombinedPath !== undefined) {
      Original.prototype.open = open;
      Original.prototype.prepare = prepare;
    }
    sqlite.DatabaseSync = Original;
    syncBuiltinESMExports();
    assert.deepEqual([...opened], []);
    if (expectedCombinedPath !== undefined) assert.deepEqual([...combined], [expectedCombinedPath]);
  };
}

export function readConfirmedModelResourceCut() {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const rows = journal.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'client_model_resource_cut' AND length(record_key) = 143 LIMIT 2`).all();
    assert.equal(rows.length, 1, 'one original cut must be durable before the provider sees a request');
    const cut = parse(rows[0].body);
    assert.equal(rows[0].revision, 3);
    assert.equal(cut.phase, 'confirmed');
    assert.equal(cut.request_binding.operation_id, cut.operation_id);
    assert.match(cut.request_binding.resource_state_cid, /^sha256:[a-f0-9]{64}$/u);
    return cut.identity;
  } finally {
    journal.close();
  }
}

type RunReference = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;

// Read the one timeout Run. The last published control can precede the current
// Checkpoint. Verify the retained evidence only when the caller supplies it.
export function failedProviderObservation(ref: RunReference, entered?: () => {
  scopeCid?: string; attemptCid?: string; evidence?: unknown;
}) {
  try {
    const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
    try {
      journal.exec('BEGIN');
      const rows = journal.prepare('SELECT record_key, revision, body FROM actql_records WHERE namespace = ? LIMIT 2');
      const single = (namespace: string) => {
        const found = rows.all(namespace);
        assert.equal(found.length, 1);
        return found[0]!;
      };
      const record = single('client_runs');
      const run = parse(record.body);
      const definition = JSON.parse(run.run_definition);
      assert.equal(definition.run_definition_cid, ref.runDefinitionCid);
      assert.equal(definition.scope_id, ref.namespaceId);
      assert.equal(JSON.parse(run.request).authority_scope_cid, ref.authorityScopeCid);
      const checkpoint = run.checkpoint && JSON.parse(run.checkpoint);
      const saved = checkpoint?.state && JSON.parse(checkpoint.state);
      if (saved) assert.equal(saved.run_id, definition.run_id);
      const intent = parse(single('client_submitted_intents').body);
      const published = intent.run_state_original && JSON.parse(intent.run_state_original);
      const state = published && JSON.parse(published.state);
      if (published) {
        assert.equal(published.run_definition_cid, ref.runDefinitionCid);
        assert.equal(state.run_id, definition.run_id);
      }
      const point = journal.prepare('SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?');
      const scope = point.get('client_model_call_scopes', ref.runDefinitionCid)?.body;
      const scopeCid = scope instanceof Uint8Array && scope.length === 142
        ? Buffer.from(scope).toString('utf8', 0, 71) : undefined;
      const ordinal = scopeCid && point.get('client_model_call_ordinals', scopeCid + ':0')?.body;
      const attempt = ordinal instanceof Uint8Array ? Buffer.from(ordinal).toString('utf8') : undefined;
      const entry = attempt && point.get('client_model_call_originals', attempt);
      const original = entry && parse(entry.body);
      const matched = !!original && original.slot === 0 && original.request_scope_cid === record.record_key &&
        original.run_definition_cid === ref.runDefinitionCid && JSON.parse(original.attempt).self_cid === attempt;
      const settlementPresent = !!attempt && matched && !!point.get('client_model_call_settlements', attempt);
      let enteredEvidenceMatches: boolean | null = null;
      if (matched && !settlementPresent && entered !== undefined) {
        try {
          const proof = entered();
          enteredEvidenceMatches = proof.scopeCid === scopeCid && proof.attemptCid === attempt && !!proof.evidence;
        } catch {enteredEvidenceMatches = false;}
      }
      const stop = state?.control?.physical_stop;
      const status = ['running', 'waiting_checkpoint', 'resuming', 'needs_reconciliation', 'succeeded', 'failed', 'cancelled']
        .find(value => value === state?.status);
      return {sameRun: true, revision: Number(record.revision), dispatchReserved: run.dispatch_reserved === true,
        physicalStartClaimed: run.physical_start_claimed === true, signedResolution: !!checkpoint?.verified_wire &&
          !!checkpoint.resolution_cid, resuming: saved?.status === 'resuming',
        publishedStatus: status ?? null, publishedRevision: Number.isSafeInteger(state?.revision) ? state.revision : null,
        publishedStop: stop === 'unknown' || stop === 'confirmed' ? stop : null,
        scopePresent: !!scopeCid, ordinalPresent: !!ordinal, attemptMatches: matched,
        settlementPresent, enteredEvidenceMatches};
    } finally {journal.close();}
  } catch {return {unavailable: true};}
}

// A single registered invocation owns the Run and its dispatch reservation.
export function assertSingleModelAdmission(ref: RunReference, state: 'SavedSuccess' | 'EnteredUnknown') {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const rows = journal.prepare('SELECT body FROM actql_records WHERE namespace = ?');
    const runs = rows.all('client_runs');
    assert.equal(runs.length, 1);
    const run = parse(runs[0].body);
    assert.equal(JSON.parse(run.run_definition).run_definition_cid, ref.runDefinitionCid);
    assert.equal(run.dispatch_reserved, true);
    for (const namespace of ['client_checkpoint_id_index', 'client_model_call_scopes', 'client_model_call_ordinals']) {
      assert.equal(rows.all(namespace).length, 1, namespace);
    }
    const attempts = rows.all('client_model_call_originals');
    assert.equal(attempts.length, 1);
    assert.equal(parse(attempts[0].body).run_definition_cid, ref.runDefinitionCid);
    assert.equal(rows.all('client_model_call_settlements').length, state === 'EnteredUnknown' ? 0 : 1);
    return attempts.length;
  } finally {journal.close();}
}

const modelScopeInputReference = (journal: DatabaseSync, ref: RunReference) => {
  const index = journal.prepare(
    "SELECT revision, body FROM actql_records WHERE namespace = 'client_model_call_scopes' AND record_key = ?",
  ).get(ref.runDefinitionCid);
  assert(index?.body instanceof Uint8Array);
  assert.equal(index.revision, 0);
  assert.equal(index.body.byteLength, 142);
  const inputCid = Buffer.from(index.body).toString('utf8', 71);
  assert.match(inputCid, /^sha256:[0-9a-f]{64}$/u);
  const key = 'captured-input:' + ref.runDefinitionCid + ':' + inputCid;
  return {key, indexCid: digest(index.body)};
};

const capturedModelInput = " FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?";

function readCapturedModelInputReference(journal: DatabaseSync, key: string) {
  const existing = journal.prepare('SELECT revision, body' + capturedModelInput).get(key);
  assert(existing?.body instanceof Uint8Array);
  assert.equal(existing.revision, 0);
  assert.equal(existing.body.byteLength, 68);
  return existing.body;
}

export function fingerprintFixtureCombinedModelInput(ref: RunReference) {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const {key, indexCid} = modelScopeInputReference(journal, ref);
    return digest(Buffer.from(indexCid + digest(readCapturedModelInputReference(journal, key))));
  } finally {
    journal.close();
  }
}

type MissingModelInputEvidence = {originalSha256: string; admittedSha256: string};

export function omitFixtureCombinedModelInput(ref: RunReference): MissingModelInputEvidence {
  // Omit the provider's retained input reference from this closed, isolated
  // fixture. Keep the Run, the selected scope, and every settled cell intact.
  const journal = new DatabaseSync(modelJournalPath);
  try {
    const {key, indexCid} = modelScopeInputReference(journal, ref);
    const existing = readCapturedModelInputReference(journal, key);
    const removed = journal.prepare('DELETE' + capturedModelInput + ' AND revision = 0 AND body = ?').run(key, existing);
    assert.equal(removed.changes, 1);
    assert.equal(journal.prepare('SELECT 1' + capturedModelInput).get(key), undefined);
    return {originalSha256: digest(Buffer.from(indexCid + digest(existing))), admittedSha256: indexCid};
  } finally {
    journal.close();
  }
}

export function verifyFixtureCombinedModelInputStillAbsent(ref: RunReference, evidence: MissingModelInputEvidence) {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const {key, indexCid} = modelScopeInputReference(journal, ref);
    assert.equal(indexCid, evidence.admittedSha256);
    assert.equal(journal.prepare('SELECT 1' + capturedModelInput).get(key), undefined);
  } finally {
    journal.close();
  }
}

export function readCombinedModelJournal(
  ref: RunReference,
  expectedState: 'EnteredUnknown' | 'SavedSuccess' | 'SavedFailure',
  requireStoppedEvidence = false,
  registeredBinding?: (scope: Uint8Array, slotCid: string) => string,
) {
  const cut = registeredBinding ? undefined : readConfirmedModelResourceCut();
  if (cut) assert.equal(cut.runDefinitionCid, ref.runDefinitionCid);
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const points = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const scope = points.get('client_model_call_scopes', ref.runDefinitionCid);
    assert(scope && scope.body instanceof Uint8Array);
    assert.equal(scope.revision, 0);
    assert.equal(scope.body.byteLength, 142);
    const scopeCid = Buffer.from(scope.body).toString('utf8', 0, 71);
    if (cut) assert.equal(scopeCid, cut.scopeCid);
    const ordinal = points.get('client_model_call_ordinals', scopeCid + ':0');
    assert(ordinal && ordinal.body instanceof Uint8Array);
    assert.equal(ordinal.revision, 0);
    const attemptCid = Buffer.from(ordinal.body).toString('utf8');
    const original = points.get('client_model_call_originals', attemptCid);
    assert(original);
    assert.equal(original.revision, 0);
    const entry = parse(original.body);
    assert.equal(entry.run_definition_cid, ref.runDefinitionCid);
    assert.equal(entry.slot, 0);
    const attempt = JSON.parse(entry.attempt), {slot_cid: slotCid} = attempt;
    assert.deepEqual([attempt.attempt, attempt.self_cid, attempt.run_definition_cid], [1, attemptCid, ref.runDefinitionCid]);
    assert.equal(JSON.parse(entry.call).model_call_slot_cid, slotCid);
    const run = parse(points.get('client_runs', entry.request_scope_cid)?.body);
    assert.deepEqual([run.dispatch_reserved, run.physical_start_claimed], [true, true]);
    const definition = JSON.parse(run.run_definition);
    const runId = definition.run_id;
    if (cut) assert.equal(runId, cut.runId);
    assert.deepEqual([definition.run_definition_cid, definition.scope_id], [ref.runDefinitionCid, ref.namespaceId]);
    assert.equal(JSON.parse(run.request).authority_scope_cid, ref.authorityScopeCid);
    const [namespace, storeAuthorityCid] = JSON.parse(run.publication_binding);
    assert.equal(namespace, ref.namespaceId);
    assert.match(storeAuthorityCid, /^sha256:[a-f0-9]{64}$/u);
    const saved = points.get('client_model_call_settlements', attemptCid);
    let settlementEvidence: Readonly<Record<string, {cid: string; holdingCid: string}>> | undefined;
    let settledAt: string | undefined;
    let settlementSha256: string | undefined;
    let stoppedEvidence: Record<string, string> | undefined;
    if (expectedState === 'EnteredUnknown') {
      assert.equal(saved, undefined);
      if (requireStoppedEvidence) {
        const roles = ['model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_dispatch_authority'];
        stoppedEvidence = Object.fromEntries(roles.map(role => {
          // Canonical order of the existing entered holding preimage.
          const key = digest(Buffer.from(JSON.stringify({attempt: 1, attempt_cid: attemptCid, phase: 'entered', role,
            run_definition_cid: ref.runDefinitionCid, scope_cid: scopeCid, slot_cid: slotCid,
            store_authority_cid: storeAuthorityCid, version: 'actql-model-scoped-private-holding/0.1'})));
          const saved = points.get('model_evidence_custody', key);
          assert(saved, `missing entered evidence for ${role}`);
          assert.equal(saved.revision, 0);
          assert(saved.body instanceof Uint8Array);
          assert.equal(saved.body.byteLength, 68);
          return [role, key];
        }));
      }
    } else {
      assert(saved);
      assert.equal(saved.revision, 0);
      settlementSha256 = digest(saved.body);
      const body = parse(saved.body);
      assert.deepEqual([body.run_definition_cid, body.scope_cid, body.slot, body.attempt_cid, body.entry_digest],
        [ref.runDefinitionCid, scopeCid, 0, attemptCid, digest(original.body)]);
      const evidence = body.evidence as {role: string; cid: string; holding_cid: string}[];
      assert.equal(new Set(evidence.map(leaf => leaf.role)).size, evidence.length);
      assert(evidence.some(leaf => leaf.role === 'model_capture_bundle'));
      settlementEvidence = Object.fromEntries(evidence.map(({role, cid, holding_cid}) => [role, {cid, holdingCid: holding_cid}]));
      assert.equal(body.store_binding, run.publication_binding);
      assert(Number.isFinite(Date.parse(body.settled_at)));
      settledAt = body.settled_at as string;
    }
    return {storeAuthorityCid, journal: {runId, scopeCid, slotCid, attemptCid, state: expectedState},
      providerBindingCid: registeredBinding ? registeredBinding(scope.body, slotCid) : cut.providerBindingCid as string, settledAt, settlementEvidence, stoppedEvidence,
      entrySha256: digest(original.body), settlementSha256};
  } finally {
    journal.close();
  }
}
