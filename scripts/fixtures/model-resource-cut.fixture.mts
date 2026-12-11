import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {access} from 'node:fs/promises';
import {createRequire, registerHooks, syncBuiltinESMExports} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

export * from 'node:sqlite';
let observedDatabase = DatabaseSync;
export {observedDatabase as DatabaseSync};

export const modelJournalPath = '.state/state/client.sqlite3';
const legacyDatabase = /(?:^|[/\\])(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u;
const parse = (body: unknown) => {
  assert(body instanceof Uint8Array);
  return JSON.parse(Buffer.from(body).toString('utf8'));
};
const digest = (bytes: unknown) => {
  assert(bytes instanceof Uint8Array);
  return `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
};

export async function assertNoLegacyModelDatabases() {
  for (const path of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
    'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3',
    'checkpoints/private-store/delivery-attempts.sqlite3']) {
    await assert.rejects(access('.state/' + path), {code: 'ENOENT'});
  }
}

export function observeLegacyModelDatabaseOpens(expectedCombinedPath?: string) {
  assert.equal(observedDatabase, DatabaseSync, 'one Model store observer per process');
  const bindings = new Set<{DatabaseSync: typeof DatabaseSync}>([
    createRequire(import.meta.url)('node:sqlite'), process.getBuiltinModule('node:sqlite')!,
  ]);
  const opened: string[] = [];
  const combined = new Set<string>();
  observedDatabase = class TrackedModelDatabase extends DatabaseSync {
    constructor(...args: ConstructorParameters<typeof DatabaseSync>) {
      const path = args[0] instanceof URL ? fileURLToPath(args[0]) : String(args[0]);
      if (legacyDatabase.test(path)) opened.push(path);
      if (expectedCombinedPath !== undefined && path.endsWith('/state/client.sqlite3')) combined.add(path);
      super(...args);
    }
  };
  const restore = [...bindings].map(binding => {
    const saved = binding.DatabaseSync;
    binding.DatabaseSync = observedDatabase;
    return () => {binding.DatabaseSync = saved;};
  });
  syncBuiltinESMExports();
  const esm = registerHooks({resolve(specifier, context, next) {
    if (specifier === 'node:sqlite' && context.parentURL !== import.meta.url && context.conditions.includes('import')) {
      return {url: import.meta.url, shortCircuit: true};
    }
    return next(specifier, context);
  }});
  return () => {
    esm.deregister();
    for (const restoreBinding of restore) restoreBinding();
    syncBuiltinESMExports();
    observedDatabase = DatabaseSync;
    assert.deepEqual(opened, []);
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

export function readCombinedModelRefusal(ref: RunReference) {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const runRows = journal.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_runs'")
      .all();
    const runs = runRows.map(({record_key, revision, body}) => {
      const run = parse(body);
      return {key: record_key, revision, run, definition: JSON.parse(run.run_definition)};
    }).filter(({run, definition}) => definition.run_definition_cid === ref.runDefinitionCid &&
      definition.scope_id === ref.namespaceId && JSON.parse(run.request).authority_scope_cid === ref.authorityScopeCid);
    assert.equal(runs.length, 1);
    const [{key, revision, run, definition}] = runs;
    assert.equal(run.dispatch_reserved, true);
    assert.equal(run.physical_start_claimed, false);
    const exists = journal.prepare('SELECT 1 FROM actql_records WHERE namespace = ? AND record_key = ?');
    assert.equal(exists.get('client_local_execution_owners', key), undefined);
    assert.equal(exists.get('client_model_call_scopes', ref.runDefinitionCid), undefined);
    const submissions = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'")
      .all().map(({body}) => parse(body)).filter(record => record.run_admission !== null &&
        JSON.parse(record.run_admission).run_definition_cid === ref.runDefinitionCid);
    assert.equal(submissions.length, 1);
    const [{run_admission: admission, run_state_original: original}] = submissions;
    assert.equal(JSON.parse(admission).request, run.request);
    const observed = JSON.parse(original);
    assert.equal(observed.manifest, null);
    const state = JSON.parse(observed.state);
    assert.equal(state.run_id, definition.run_id);
    assert.equal(state.status, 'failed');
    assert.deepEqual(state.control, {revision, cancellation_requested: false, physical_stop: 'confirmed'});
    return {preDispatchRefusal: true, scopes: 0};
  } finally {
    journal.close();
  }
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
) {
  const cut = readConfirmedModelResourceCut();
  assert.equal(cut.runDefinitionCid, ref.runDefinitionCid);
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const points = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const {scopeCid, runId} = cut;
    const scope = points.get('client_model_call_scopes', ref.runDefinitionCid);
    assert(scope && scope.body instanceof Uint8Array);
    assert.equal(scope.revision, 0);
    assert.equal(scope.body.byteLength, 142);
    assert.equal(Buffer.from(scope.body).toString('utf8', 0, 71), scopeCid);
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
    assert.deepEqual([definition.run_id, definition.run_definition_cid, definition.scope_id],
      [runId, ref.runDefinitionCid, ref.namespaceId]);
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
      providerBindingCid: cut.providerBindingCid as string, settledAt, settlementEvidence, stoppedEvidence,
      entrySha256: digest(original.body), settlementSha256};
  } finally {
    journal.close();
  }
}
