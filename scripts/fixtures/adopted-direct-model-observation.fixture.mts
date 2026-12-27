import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {adoptedDirectModelCases} from './direct-model-physical.fixture.mjs';
import {requireModelEvidenceRecord} from './model-resource-cut.fixture.mjs';

type Reference = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type Case = typeof adoptedDirectModelCases[number];
type Evidence = {role: string; cid: string; holding_cid: string};
const cid = (value: BinaryLike) => 'sha256:' + createHash('sha256').update(value).digest('hex');
const cids = /^sha256:[0-9a-f]{64}$/u;
const json = (value: unknown) => {
  assert(value instanceof Uint8Array);
  return JSON.parse(Buffer.from(value).toString('utf8'));
};

export function readDirectRawDenial(project: string, ref: Reference) {
  const db = new DatabaseSync(join(project, 'state/client.sqlite3'), {readOnly: true});
  try {
    const rows = db.prepare('SELECT body FROM actql_records WHERE namespace = ?');
    const runs = rows.all('client_runs');
    assert.equal(runs.length, 1);
    const run = json(runs[0].body);
    assert.equal(JSON.parse(run.run_definition).run_definition_cid, ref.runDefinitionCid);
    const checkpoint = JSON.parse(run.checkpoint);
    const approval = JSON.parse(checkpoint.verified_wire).resolution;
    assert.deepEqual([approval.decision, approval.run_definition_cid, approval.resolution_cid],
      ['approved', ref.runDefinitionCid, checkpoint.resolution_cid]);
    for (const name of ['client_model_call_ordinals', 'client_model_call_originals', 'client_model_call_settlements']) {
      assert.equal(rows.get(name), undefined, name);
    }
    return {runId: approval.run_id, checkpointCid: approval.checkpoint_cid, resolutionCid: approval.resolution_cid};
  } finally { db.close(); }
}

export function countAdoptedDirectWork(project: string) {
  const database = new DatabaseSync(join(project, 'state/client.sqlite3'), {readOnly: true});
  try {
    const counts = database.prepare(`SELECT
      count(CASE WHEN namespace = 'client_model_call_originals' THEN 1 END) AS starts,
      count(CASE WHEN namespace LIKE 'native-credential-use:%' THEN 1 END) AS credentialUses
      FROM actql_records`).get();
    assert(counts && typeof counts.starts === 'number' && typeof counts.credentialUses === 'number');
    return {starts: counts.starts, credentialUses: counts.credentialUses};
  } finally {database.close();}
}

// Bind the public observation to one original combined Journal attempt.
export function readAdoptedDirectModel(project: string, ref: Reference, observed: Case | 'before-response') {
  const database = new DatabaseSync(join(project, 'state/client.sqlite3'), {readOnly: true});
  try {
    const exact = database.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const attempts = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_model_call_originals' LIMIT 2").all();
    assert.equal(attempts.length, 1);
    const [record] = attempts;
    assert.equal(record.revision, 0);
    const entry = json(record.body), attempt = JSON.parse(entry.attempt), call = JSON.parse(entry.call);
    assert.deepEqual([entry.run_definition_cid, entry.slot, attempt.attempt, attempt.self_cid, call.model_call_slot_cid],
      [ref.runDefinitionCid, 0, 1, record.record_key, attempt.slot_cid]);
    const run = json(exact.get('client_runs', entry.request_scope_cid)?.body);
    assert.equal(run.dispatch_reserved, true);
    assert.equal(run.physical_start_claimed, true);
    assert.equal(JSON.parse(run.request).authority_scope_cid, ref.authorityScopeCid);
    const definition = JSON.parse(run.run_definition);
    assert.deepEqual([definition.run_definition_cid, definition.scope_id], [ref.runDefinitionCid, ref.namespaceId]);
    const [namespace, authority] = JSON.parse(run.publication_binding);
    assert.equal(namespace, ref.namespaceId);
    assert.match(authority, cids);
    const scope = exact.get('client_model_call_scopes', ref.runDefinitionCid);
    assert.equal(scope?.revision, 0);
    assert(scope!.body instanceof Uint8Array);
    assert.equal(scope!.body.byteLength, 142);
    const scopeCid = Buffer.from(scope!.body).toString('utf8', 0, 71);
    assert.match(scopeCid, cids);
    const uses = database.prepare("SELECT namespace, record_key FROM actql_records WHERE namespace LIKE 'native-credential-use:%' LIMIT 2").all();
    assert.equal(uses.length, 1);
    const [use] = uses;
    assert(typeof use.namespace === 'string' && typeof use.record_key === 'string');
    const outcome = exact.get(use.namespace.replace('native-credential-use:', 'native-credential-outcome:'), use.record_key);
    assert(outcome?.body instanceof Uint8Array);
    assert.equal(Buffer.from(outcome.body).toString('utf8').split('\n')[0], 'succeeded');
    const recorded = exact.get('client_model_call_settlements', attempt.self_cid);
    const lost = observed.endsWith('-response-loss');
    const unknown = lost || observed === 'direct-partial-raw';
    const rateLimited = observed.endsWith('-rate-limit');
    const refused = rateLimited || observed.endsWith('-complete-refusal');
    const journal = {runId: definition.run_id as string, scopeCid, slotCid: attempt.slot_cid as string,
      attemptCid: attempt.self_cid as string, state: recorded === undefined
        ? observed === 'before-response' ? 'Entered' : 'EnteredUnknown'
        : refused ? 'SavedFailure' : 'SavedSuccess'};
    const holdingCid = cid(JSON.stringify({attempt: 1, attempt_cid: journal.attemptCid, phase: 'entered',
      role: 'model_raw_response', run_definition_cid: ref.runDefinitionCid, scope_cid: scopeCid,
      slot_cid: journal.slotCid, store_authority_cid: authority, version: 'actql-model-scoped-private-holding/0.1'}));
    if (observed === 'before-response' || lost) {
      assert.equal(recorded, undefined, 'An unanswered Call must not have a settlement');
      assert.equal(exact.get('model_evidence_custody', holdingCid), undefined, 'An unanswered Call has no Raw response');
      return {journal};
    }
    let evidence: Evidence[] = [];
    if (unknown) {
      assert.equal(recorded, undefined, 'An incomplete response must leave the attempt unsettled');
    } else {
      assert.equal(recorded?.revision, 0);
      const settlement = json(recorded!.body);
      assert(record.body instanceof Uint8Array);
      assert.deepEqual([settlement.attempt_cid, settlement.entry_digest, settlement.scope_cid, settlement.store_binding],
        [journal.attemptCid, cid(record.body), scopeCid, run.publication_binding]);
      assert.equal(settlement.run_definition_cid, ref.runDefinitionCid);
      evidence = settlement.evidence;
      assert.equal(new Set(evidence.map(leaf => leaf.role)).size, evidence.length);
    }
    const one = (role: string) => {
      const selected = evidence.filter(leaf => leaf.role === role);
      assert.equal(selected.length, 1, role);
      return selected[0];
    };
    const entered = requireModelEvidenceRecord(database, holdingCid, 65_536);
    if (unknown) return {journal, raw: {holdingCid, storeAuthorityCid: authority as string, objectCids: [entered.cid]}};

    const locate = (role: string) => {
      const selected = one(role);
      assert.match(selected.cid, cids);
      const expected = cid(JSON.stringify({attempt: 1, attempt_cid: journal.attemptCid, phase: 'settled',
        role, run_definition_cid: ref.runDefinitionCid, scope_cid: scopeCid, slot_cid: journal.slotCid,
        store_authority_cid: authority, version: 'actql-model-scoped-private-holding/0.1'}));
      assert.equal(selected.holding_cid, expected);
      return {evidenceCid: selected.cid, objectCid: requireModelEvidenceRecord(database, expected, 65_536).cid};
    };
    locate('model_capture_bundle');
    const accounting = locate('model_attempt_accounting');
    if (refused) locate('model_attempt_outcome');
    const link = locate(refused ? 'model_raw_response' : 'model_invocation_evidence');
    return {journal, raw: {holdingCid, storeAuthorityCid: authority as string, linkCid: link.evidenceCid, objectCids: [link.objectCid, entered.cid]},
      ...(refused ? {} : {usageEvidenceCid: accounting.evidenceCid})};
  } finally {database.close();}
}
