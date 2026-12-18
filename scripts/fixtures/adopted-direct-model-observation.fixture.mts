import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {directChatResponse} from './direct-model-physical.fixture.mjs';

type Reference = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type Evidence = {role: string; cid: string; holding_cid: string};
const cid = (value: BinaryLike) => 'sha256:' + createHash('sha256').update(value).digest('hex');
const cids = /^sha256:[0-9a-f]{64}$/u;
const json = (value: unknown) => {
  assert(value instanceof Uint8Array);
  return JSON.parse(Buffer.from(value).toString('utf8'));
};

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

// Inspect the fixture's own combined Journal. Only its held ciphertext and
// adopted fixture key are read; execution still goes through the public SDK.
export function readAdoptedDirectModel(project: string, ref: Reference, settled: boolean) {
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
    const journal = {runId: definition.run_id as string, scopeCid, slotCid: attempt.slot_cid as string,
      attemptCid: attempt.self_cid as string, state: 'SavedSuccess'};
    if (!settled) {
      assert.equal(recorded, undefined, 'The durable Call and credential use must precede the response');
      return {journal, credentialUses: uses.length};
    }
    assert.equal(recorded?.revision, 0);
    const settlement = json(recorded!.body);
    assert(record.body instanceof Uint8Array);
    assert.deepEqual([settlement.attempt_cid, settlement.entry_digest, settlement.scope_cid, settlement.store_binding],
      [journal.attemptCid, cid(record.body), scopeCid, run.publication_binding]);
    assert.equal(settlement.run_definition_cid, ref.runDefinitionCid);
    const evidence: Evidence[] = settlement.evidence;
    assert.equal(new Set(evidence.map(leaf => leaf.role)).size, evidence.length);
    const one = (role: string) => {
      const selected = evidence.filter(leaf => leaf.role === role);
      assert.equal(selected.length, 1, role);
      return selected[0];
    };
    one('model_capture_bundle');
    const invocation = one('model_invocation_evidence'), accounting = one('model_attempt_accounting');
    const key = readFileSync(join(project, 'state/private-evidence.key'));
    assert.equal(key.length, 32);
    const read = (holding: string, role: string, identity: string) => {
      const cell = exact.get('model_evidence_custody', holding);
      assert.equal(cell?.revision, 0);
      assert(cell!.body instanceof Uint8Array && cell!.body.byteLength <= 65536);
      const wire = json(cell!.body);
      const version = 'actql-private-publication-evidence/0.1';
      assert.equal(wire.version, version);
      const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(wire.nonce, 'base64'));
      decipher.setAAD(Buffer.from(version + '\0' + role + '\0' + identity));
      decipher.setAuthTag(Buffer.from(wire.tag, 'base64'));
      const bytes = Buffer.concat([decipher.update(Buffer.from(wire.ciphertext, 'base64')), decipher.final()]);
      try {return {text: bytes.toString('utf8'), objectCid: cid(cell!.body)};}
      finally {bytes.fill(0);}
    };
    try {
      const usageWire = read(accounting.holding_cid, accounting.role, accounting.cid);
      const usage = JSON.parse(usageWire.text);
      assert.deepEqual([usage.self_cid, usage.attempt_cid, usage.slot_cid, usage.input_tokens, usage.output_tokens],
        [accounting.cid, journal.attemptCid, journal.slotCid, 2, 3]);

      // A successful Native invocation references the original Raw capture
      // from its settlement evidence. Read the entered object it names.
      const invokedWire = read(invocation.holding_cid, invocation.role, invocation.cid);
      const invoked = JSON.parse(invokedWire.text);
      const rawCid = invoked.raw_response_artifact_cid;
      assert(typeof rawCid === 'string' && cids.test(rawCid));
      assert.deepEqual([invoked.attempt, invoked.model_call_slot_cid, invoked.provider_request_id,
        invoked.input_tokens, invoked.output_tokens, invoked.response_complete],
      [1, journal.slotCid, 'installed-1', 2, 3, true]);
      const holdingCid = cid(JSON.stringify({attempt: 1, attempt_cid: journal.attemptCid, phase: 'entered',
        role: 'model_raw_response', run_definition_cid: ref.runDefinitionCid, scope_cid: scopeCid,
        slot_cid: journal.slotCid, store_authority_cid: authority, version: 'actql-model-scoped-private-holding/0.1'}));
      const entered = read(holdingCid, 'model_raw_response', rawCid);
      const [descriptor, encoded, ...extra] = entered.text.split('\n');
      assert.deepEqual(extra, []);
      assert.equal(encoded, Buffer.from(directChatResponse).toString('base64'));
      const facts = JSON.parse(descriptor);
      assert.deepEqual([facts.self_cid, facts.attempt_cid, facts.scope_cid, facts.slot_cid, facts.run_definition_cid,
        facts.store_authority_cid, facts.http_status, facts.transport_eof, facts.content_cid, facts.byte_count],
      [rawCid, journal.attemptCid, scopeCid, journal.slotCid, ref.runDefinitionCid, authority,
        200, true, cid(directChatResponse), Buffer.byteLength(directChatResponse)]);
      return {journal, credentialUses: uses.length, usage: {input_tokens: usage.input_tokens as number,
        output_tokens: usage.output_tokens as number, accounting_evidence_cid: accounting.cid,
        raw_response_artifact_cid: rawCid, attempt_cid: journal.attemptCid},
      raw: {holdingCid, descriptorCid: rawCid, contentCid: facts.content_cid, byteCount: facts.byte_count,
        httpStatus: facts.http_status, transportEof: facts.transport_eof, objectCids: [invokedWire.objectCid, entered.objectCid]}};
    } finally {key.fill(0);}
  } finally {database.close();}
}
