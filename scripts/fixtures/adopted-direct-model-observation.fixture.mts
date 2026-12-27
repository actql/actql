import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {adoptedDirectModelProfile, directPartialResponseBody, directProviderRefusalBody,
  type adoptedDirectModelCases} from './direct-model-physical.fixture.mjs';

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

// Inspect the fixture's own combined Journal. Only its held ciphertext and
// adopted fixture key are read; execution still goes through the public SDK.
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
    const key = readFileSync(join(project, 'state/private-evidence.key'));
    assert.equal(key.length, 32);
    const envelopeVersion = 'actql-private-publication-evidence/0.1';
    const read = (holding: string, role: string, identity?: string) => {
      const cell = exact.get('model_evidence_custody', holding);
      assert.equal(cell?.revision, 0, 'Missing original Model evidence for ' + role);
      assert(cell!.body instanceof Uint8Array && cell!.body.byteLength <= 65536);
      const wire = json(cell!.body);
      assert.equal(wire.version, envelopeVersion);
      const nonce = Buffer.from(wire.nonce, 'base64'), ciphertext = Buffer.from(wire.ciphertext, 'base64');
      const open = () => createDecipheriv('aes-256-gcm', key, nonce);
      if (identity === undefined) {
        // An unsettled attempt has no settlement index. In this private
        // fixture, use the encrypted descriptor only to select the AAD, then
        // authenticate the exact original before reading any evidence.
        const preview = open().update(ciphertext);
        try {
          const delimiter = preview.indexOf(10);
          assert(delimiter > 0);
          const candidate = JSON.parse(preview.toString('utf8', 0, delimiter)).self_cid;
          assert(typeof candidate === 'string' && cids.test(candidate));
          identity = candidate;
        } finally {preview.fill(0);}
      }
      const decipher = open();
      decipher.setAAD(Buffer.from(envelopeVersion + '\0' + role + '\0' + identity));
      decipher.setAuthTag(Buffer.from(wire.tag, 'base64'));
      const bytes = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
      try {return {identity, text: bytes.toString('utf8'), objectCid: cid(cell!.body)};}
      finally {bytes.fill(0);}
    };
    try {
      let rawCid: string | undefined, linkObjectCid: string | undefined, settledDescriptor: string | undefined, usage;
      if (!unknown) {
        one('model_capture_bundle');
        const accounting = one('model_attempt_accounting');
        const amount = JSON.parse(read(accounting.holding_cid, accounting.role, accounting.cid).text);
        assert.deepEqual([amount.self_cid, amount.attempt_cid, amount.slot_cid, amount.input_tokens, amount.output_tokens],
          [accounting.cid, journal.attemptCid, journal.slotCid, ...(refused ? [null, null] : [2, 3])]);
        if (refused) {
          const failure = one('model_attempt_outcome');
          const outcome = JSON.parse(read(failure.holding_cid, failure.role, failure.cid).text);
          assert.deepEqual([outcome.attempt_cid, outcome.category, outcome.failure],
            [journal.attemptCid, 'provider_failure', rateLimited ? 'rate_limit' : 'provider_error']);
          const raw = one('model_raw_response');
          rawCid = raw.cid;
          const link = read(raw.holding_cid, 'model_raw_response_descriptor', raw.cid);
          settledDescriptor = link.text;
          linkObjectCid = link.objectCid;
        } else {
          // The successful settlement references the original Raw capture
          // through the invocation evidence.
          const invocation = one('model_invocation_evidence');
          const invokedWire = read(invocation.holding_cid, invocation.role, invocation.cid);
          const invoked = JSON.parse(invokedWire.text);
          rawCid = invoked.raw_response_artifact_cid;
          assert(typeof rawCid === 'string' && cids.test(rawCid));
          assert.deepEqual([invoked.attempt, invoked.model_call_slot_cid, invoked.provider_request_id,
            invoked.input_tokens, invoked.output_tokens, invoked.response_complete],
          [1, journal.slotCid, 'installed-1', 2, 3, true]);
          linkObjectCid = invokedWire.objectCid;
          usage = {input_tokens: amount.input_tokens as number,
            output_tokens: amount.output_tokens as number, accounting_evidence_cid: accounting.cid,
            raw_response_artifact_cid: rawCid, attempt_cid: journal.attemptCid};
        }
      }
      const entered = read(holdingCid, 'model_raw_response', rawCid);
      const [descriptor, encoded, ...extra] = entered.text.split('\n');
      assert.deepEqual(extra, []);
      if (settledDescriptor !== undefined) assert.equal(descriptor, settledDescriptor);
      const expectedBody = unknown ? directPartialResponseBody
        : refused ? directProviderRefusalBody : adoptedDirectModelProfile(observed).response;
      assert.equal(encoded, Buffer.from(expectedBody).toString('base64'));
      const facts = JSON.parse(descriptor);
      assert.deepEqual([facts.self_cid, facts.attempt_cid, facts.scope_cid, facts.slot_cid, facts.run_definition_cid,
        facts.store_authority_cid, facts.http_status, facts.transport_eof, facts.content_cid, facts.byte_count],
      [entered.identity, journal.attemptCid, scopeCid, journal.slotCid, ref.runDefinitionCid, authority,
        rateLimited ? 429 : unknown || refused ? 503 : 200, !unknown, cid(expectedBody), Buffer.byteLength(expectedBody)]);
      // An unsettled capture owns one sealed object containing both the
      // authenticated descriptor and the exact observed response bytes.
      return {journal, usage, raw: {holdingCid, descriptorCid: entered.identity, contentCid: facts.content_cid,
        byteCount: facts.byte_count, httpStatus: facts.http_status, transportEof: facts.transport_eof,
        objectCids: linkObjectCid === undefined ? [entered.objectCid] : [linkObjectCid, entered.objectCid]}};
    } finally {key.fill(0);}
  } finally {database.close();}
}
