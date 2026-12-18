// Observe the exact settled attempts in the adopted fixture's combined Journal.
import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';

const cid = /^sha256:[0-9a-f]{64}$/u;
type Leaf = {role: string; cid: string; holding_cid: string};
type Observation = {attemptCid: string; modelTaskCid: string; providerId: string; slotCid: string;
  objects: {cid: string; byteCount: number}[]} &
  ({rawCid: string; contentCid: string; tokens: number[]} | {terminalFailure: string});
const json = (body: unknown) => {
  assert(body instanceof Uint8Array);
  return JSON.parse(Buffer.from(body).toString('utf8'));
};

export function adoptedRegisteredEvidence(project: string, definition: string, terminal = false) {
  const journal = new DatabaseSync(project + '/state/client.sqlite3', {readOnly: true});
  const key = readFileSync(project + '/state/private-evidence.key');
  try {
    assert.equal(key.byteLength, 32);
    const record = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const attempts = journal.prepare(`SELECT record_key, body FROM actql_records WHERE namespace = 'client_model_call_originals'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key LIMIT 3`).all(definition);
    const read = (leaf: Leaf, role = leaf.role) => {
      assert.match(leaf.cid, cid);
      assert.match(leaf.holding_cid, cid);
      const saved = record.get('model_evidence_custody', leaf.holding_cid);
      assert.equal(saved?.revision, 0);
      const ciphertext = saved!.body;
      assert(ciphertext instanceof Uint8Array);
      const original = json(ciphertext);
      const version = 'actql-private-publication-evidence/0.1';
      assert.equal(original.version, version);
      const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(original.nonce, 'base64'));
      decipher.setAAD(Buffer.from(version + '\0' + role + '\0' + leaf.cid));
      decipher.setAuthTag(Buffer.from(original.tag, 'base64'));
      const bytes = Buffer.concat([decipher.update(Buffer.from(original.ciphertext, 'base64')), decipher.final()]);
      try {return {text: bytes.toString('utf8'), object: {
        cid: 'sha256:' + createHash('sha256').update(ciphertext).digest('hex'), byteCount: ciphertext.byteLength,
      }};} finally {bytes.fill(0);}
    };
    return attempts.map((attempt): Observation => {
      assert(typeof attempt.record_key === 'string');
      const entry = json(attempt.body);
      const original = JSON.parse(entry.attempt);
      const settled = record.get('client_model_call_settlements', attempt.record_key);
      assert.equal(settled?.revision, 0);
      const settlement = json(settled!.body);
      assert.deepEqual([settlement.run_definition_cid, settlement.attempt_cid], [definition, attempt.record_key]);
      const one = (role: string) => {
        const leaves = (settlement.evidence as Leaf[]).filter(leaf => leaf.role === role);
        assert.equal(leaves.length, 1, role);
        return leaves[0];
      };
      assert.match(original.model_task_cid, cid);
      const identity = {attemptCid: attempt.record_key, modelTaskCid: original.model_task_cid,
        providerId: original.provider_id, slotCid: original.slot_cid};
      if (terminal) {
        const savedOutcome = read(one('model_attempt_outcome'));
        const outcome = JSON.parse(savedOutcome.text);
        assert.deepEqual([outcome.attempt_cid, outcome.slot_cid], [identity.attemptCid, identity.slotCid]);
        assert.equal(typeof outcome.failure, 'string');
        return {...identity, terminalFailure: outcome.failure, objects: [savedOutcome.object]};
      }
      const accounting = JSON.parse(read(one('model_attempt_accounting')).text);
      const invocationOriginal = read(one('model_invocation_evidence'));
      const invocation = JSON.parse(invocationOriginal.text);
      assert.deepEqual([accounting.attempt_cid, accounting.slot_cid, invocation.model_call_slot_cid,
        invocation.response_complete, accounting.input_tokens, accounting.output_tokens,
        invocation.input_tokens, invocation.output_tokens],
      [attempt.record_key, original.slot_cid, accounting.slot_cid, true, 2, 3, 2, 3]);
      const rawCid = invocation.raw_response_artifact_cid as string;
      assert.match(rawCid, cid);
      const holdingCid = 'sha256:' + createHash('sha256').update(JSON.stringify({
        attempt: 1, attempt_cid: attempt.record_key, phase: 'entered', role: 'model_raw_response',
        run_definition_cid: definition, scope_cid: settlement.scope_cid, slot_cid: accounting.slot_cid,
        store_authority_cid: JSON.parse(settlement.store_binding)[1], version: 'actql-model-scoped-private-holding/0.1',
      })).digest('hex');
      const raw = read({role: 'model_raw_response', cid: rawCid, holding_cid: holdingCid});
      const [descriptor, encoded, ...extra] = raw.text.split('\n');
      assert.deepEqual(extra, []);
      const facts = JSON.parse(descriptor);
      const bytes = Buffer.from(encoded, 'base64');
      const contentCid = 'sha256:' + createHash('sha256').update(bytes).digest('hex');
      assert.deepEqual([facts.self_cid, facts.attempt_cid, facts.content_cid, facts.byte_count,
        facts.http_status, facts.transport_eof],
      [rawCid, attempt.record_key, contentCid, bytes.length, 200, true]);
      return {...identity, rawCid, contentCid, tokens: [accounting.input_tokens, accounting.output_tokens],
        objects: [invocationOriginal.object, raw.object]};
    });
  } finally {key.fill(0); journal.close();}
}
