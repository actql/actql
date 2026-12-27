// Observe the exact settled attempts in the adopted fixture's combined Journal.
import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {requireModelEvidenceRecord} from './model-resource-cut.fixture.mjs';

const cid = /^sha256:[0-9a-f]{64}$/u;
type Leaf = {role: string; cid: string; holding_cid: string};
type HttpFailure = {status: number; responseBody: string};
type FailureJournal = {state: 'SavedFailure'; settled: true; settledAt: string; scopeCid: string;
  slotCid: string; attemptCid: string; providerBindingCid: string;
  evidence: Record<string, {cid: string; holdingCid: string}>;
  raw: {cid: string; holdingCid: string; recordCid: string}};
const digest = (bytes: Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
type Observation = {attemptCid: string; modelTaskCid: string; providerId: string; slotCid: string;
  objects: {cid: string; byteCount: number}[]} &
  ({state: 'SavedSuccess'; invocationCid: string; accountingCid: string; rawHoldingCid: string} |
    {state: 'SavedFailure'; outcomeCid: string; failureJournal?: FailureJournal});
const json = (body: unknown) => {
  assert(body instanceof Uint8Array);
  return JSON.parse(Buffer.from(body).toString('utf8'));
};

function openEvidence<T>(ciphertext: Uint8Array, role: string, identity: string, key: Buffer, use: (original: Buffer) => T): T {
  const original = json(ciphertext);
  const version = 'actql-private-publication-evidence/0.1';
  assert.equal(original.version, version);
  const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(original.nonce, 'base64'));
  decipher.setAAD(Buffer.from(version + '\0' + role + '\0' + identity));
  decipher.setAuthTag(Buffer.from(original.tag, 'base64'));
  const bytes = Buffer.concat([decipher.update(Buffer.from(original.ciphertext, 'base64')), decipher.final()]);
  try {return use(bytes);} finally {bytes.fill(0);}
}

function retainedRegisteredProvider(project: string, definition: string, scope: Uint8Array,
  recorded: Uint8Array, slotCid: string, key: Buffer) {
  assert.equal(scope.length, 142);
  const index = Buffer.from(scope);
  const scopeCid = index.toString('utf8', 0, 71), inputCid = index.toString('utf8', 71);
  assert.match(scopeCid, cid);
  assert.match(inputCid, cid);
  assert.equal(recorded.length, 68);
  const reference = Buffer.from(recorded);
  const ciphertext = readFileSync(join(project, 'results', '.model-evidence', 'input-' + definition.slice(7) + '-' + inputCid.slice(7)));
  assert.equal(ciphertext.length, reference.readUInt32LE());
  assert.equal(digest(ciphertext), 'sha256:' + reference.toString('utf8', 4));
  return openEvidence(ciphertext, 'captured_input', inputCid, key, bytes => {
    assert.equal(digest(bytes), inputCid);
    const input = json(bytes), bound = JSON.parse(input.originals.scopeWire), provider = JSON.parse(input.originals.providerBindingWire);
    assert.deepEqual([input.scopeCid, bound.self_cid, bound.run_definition_cid, bound.model_call_slot_cids,
      bound.provider_binding_cid], [scopeCid, scopeCid, definition, [slotCid], provider.self_cid]);
    assert.match(provider.self_cid, cid);
    return provider.self_cid as string;
  });
}

export function adoptedProviderBinding(project: string, definition: string, scope: Uint8Array, slotCid: string) {
  const key = readFileSync(project + '/state/private-evidence.key');
  const journal = new DatabaseSync(project + '/state/client.sqlite3', {readOnly: true});
  try {
    const inputCid = Buffer.from(scope).toString('utf8', 71);
    const input = journal.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?")
      .get('captured-input:' + definition + ':' + inputCid);
    assert(input?.revision === 0 && input.body instanceof Uint8Array);
    return retainedRegisteredProvider(project, definition, scope, input.body, slotCid, key);
  } finally {key.fill(0); journal.close();}
}

export function adoptedRegisteredEvidence(project: string, definition: string, terminal: boolean | HttpFailure = false) {
  const journal = new DatabaseSync(project + '/state/client.sqlite3', {readOnly: true});
  try {
    assert.match(definition, cid);
    const record = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const attempts = journal.prepare(`SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_model_call_originals'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key LIMIT 3`).all(definition);
    return attempts.map((attempt): Observation => {
      assert(typeof attempt.record_key === 'string' && attempt.body instanceof Uint8Array);
      assert.equal(attempt.revision, 0);
      const entry = json(attempt.body);
      const original = JSON.parse(entry.attempt);
      const settled = record.get('client_model_call_settlements', attempt.record_key);
      assert.equal(settled?.revision, 0);
      const settlement = json(settled!.body);
      assert.deepEqual([settlement.run_definition_cid, settlement.attempt_cid, settlement.entry_digest,
        settlement.request_scope_cid, settlement.slot],
      [definition, attempt.record_key, digest(attempt.body), entry.request_scope_cid, entry.slot]);
      const run = json(record.get('client_runs', entry.request_scope_cid)?.body);
      const [namespace, authority] = JSON.parse(settlement.store_binding);
      const authorization = JSON.parse(entry.authority);
      assert.equal(run.publication_binding, settlement.store_binding);
      assert.deepEqual([JSON.parse(run.run_definition).scope_id, settlement.scope_cid],
        [namespace, authorization.model_invocation_scope_cid]);
      for (const id of [authority, original.model_task_cid, original.slot_cid, settlement.scope_cid]) {
        assert.match(id, cid);
      }
      const identity = {attemptCid: attempt.record_key, modelTaskCid: original.model_task_cid,
        providerId: original.provider_id, slotCid: original.slot_cid};
      const holding = (role: string, phase: 'entered' | 'settled') => digest(Buffer.from(JSON.stringify({
        attempt: 1, attempt_cid: identity.attemptCid, phase, role,
        run_definition_cid: definition, scope_cid: settlement.scope_cid, slot_cid: identity.slotCid,
        store_authority_cid: authority, version: 'actql-model-scoped-private-holding/0.1',
      })));
      const read = (role: string) => {
        const leaves = (settlement.evidence as Leaf[]).filter(leaf => leaf.role === role);
        assert.equal(leaves.length, 1, role);
        const [leaf] = leaves;
        assert.match(leaf.cid, cid);
        assert.equal(leaf.holding_cid, holding(role, 'settled'));
        return {cid: leaf.cid, holdingCid: leaf.holding_cid, object: requireModelEvidenceRecord(journal, leaf.holding_cid)};
      };
      if (terminal) {
        const outcome = read('model_attempt_outcome');
        if (terminal === true) {
          return {...identity, state: 'SavedFailure', outcomeCid: outcome.cid, objects: [outcome.object]};
        }
        assert.equal(entry.slot, 0);
        const scope = record.get('client_model_call_scopes', definition);
        assert(scope?.revision === 0 && scope.body instanceof Uint8Array);
        assert.equal(Buffer.from(scope.body).toString('utf8', 0, 71), settlement.scope_cid);
        assert.deepEqual([run.dispatch_reserved, run.physical_start_claimed], [true, true]);
        assert.equal(typeof settlement.settled_at, 'string');
        assert(Number.isFinite(Date.parse(settlement.settled_at)));
        const providerBindingCid = adoptedProviderBinding(project, definition, scope.body, identity.slotCid);
        const roles = ['model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_capture_bundle',
          'model_dispatch_authority', 'model_raw_response', 'model_slot_capture'];
        assert.deepEqual((settlement.evidence as Leaf[]).map(leaf => leaf.role).sort(), roles);
        const leaves = Object.fromEntries(roles.map(role => {
          const {cid, holdingCid} = role === 'model_attempt_outcome' ? outcome : read(role);
          return [role, {cid, holdingCid}];
        }));
        const holdingCid = holding('model_raw_response', 'entered');
        const raw = requireModelEvidenceRecord(journal, holdingCid);
        return {...identity, state: 'SavedFailure', outcomeCid: outcome.cid, objects: [outcome.object, raw],
          failureJournal: {state: 'SavedFailure', settled: true, settledAt: settlement.settled_at,
            scopeCid: settlement.scope_cid, slotCid: identity.slotCid, attemptCid: identity.attemptCid,
            providerBindingCid, evidence: leaves,
            raw: {cid: leaves.model_raw_response.cid, holdingCid, recordCid: raw.cid}}};
      }
      const accounting = read('model_attempt_accounting');
      const invocation = read('model_invocation_evidence');
      const rawHoldingCid = holding('model_raw_response', 'entered');
      const raw = requireModelEvidenceRecord(journal, rawHoldingCid);
      return {...identity, state: 'SavedSuccess', invocationCid: invocation.cid, accountingCid: accounting.cid,
        rawHoldingCid, objects: [invocation.object, raw]};
    });
  } finally {journal.close();}
}
