// Observe the exact settled attempts in the adopted fixture's combined Journal.
import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const cid = /^sha256:[0-9a-f]{64}$/u;
type Leaf = {role: string; cid: string; holding_cid: string};
type HttpFailure = {status: number; responseBody: string};
type UsageFixture = 'reported' | 'zero' | 'absent';
type FailureJournal = {state: 'SavedFailure'; settled: true; settledAt: string; scopeCid: string;
  slotCid: string; attemptCid: string; providerBindingCid: string;
  evidence: Record<string, {cid: string; holdingCid: string}>;
  raw: {cid: string; contentCid: string; byteCount: number; httpStatus: number; transportEof: true}};
const digest = (bytes: Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
type Observation = {attemptCid: string; modelTaskCid: string; providerId: string; slotCid: string;
  objects: {cid: string; byteCount: number}[]} &
  ({rawCid: string; contentCid: string; tokens: (number | null)[]} | {terminalFailure: string; failureJournal?: FailureJournal});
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

export function adoptedRegisteredEvidence(project: string, definition: string, terminal: boolean | HttpFailure = false,
  usage: UsageFixture = 'reported') {
  const expectedTokens = usage === 'zero' ? [0, 0] : usage === 'absent' ? [null, null] : [2, 3];
  const journal = new DatabaseSync(project + '/state/client.sqlite3', {readOnly: true});
  const key = readFileSync(project + '/state/private-evidence.key');
  try {
    assert.equal(key.byteLength, 32);
    assert.match(definition, cid);
    const record = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const attempts = journal.prepare(`SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_model_call_originals'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key LIMIT 3`).all(definition);
    const read = (leaf: Leaf, role = leaf.role) => {
      assert.match(leaf.cid, cid);
      assert.match(leaf.holding_cid, cid);
      const saved = record.get('model_evidence_custody', leaf.holding_cid);
      assert.equal(saved?.revision, 0);
      const ciphertext = saved!.body;
      assert(ciphertext instanceof Uint8Array);
      return {text: openEvidence(ciphertext, role, leaf.cid, key, bytes => bytes.toString('utf8')),
        object: {cid: digest(ciphertext), byteCount: ciphertext.byteLength}};
    };
    return attempts.map((attempt): Observation => {
      assert(typeof attempt.record_key === 'string' && attempt.body instanceof Uint8Array);
      assert.equal(attempt.revision, 0);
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
        if (terminal === true) {
          return {...identity, terminalFailure: outcome.failure, objects: [savedOutcome.object]};
        }
        assert.deepEqual([outcome.category, outcome.failure],
          ['provider_failure', terminal.status === 429 ? 'rate_limit' : 'provider_error']);
        assert.equal(entry.slot, 0);
        const scope = record.get('client_model_call_scopes', definition);
        assert(scope?.revision === 0 && scope.body instanceof Uint8Array);
        const inputCid = Buffer.from(scope.body).toString('utf8', 71);
        const input = record.get('model_evidence_custody', 'captured-input:' + definition + ':' + inputCid);
        assert(input?.revision === 0 && input.body instanceof Uint8Array);
        const [namespace, authority] = JSON.parse(settlement.store_binding);
        const run = json(record.get('client_runs', entry.request_scope_cid)?.body);
        assert.equal(run.publication_binding, settlement.store_binding);
        assert.equal(JSON.parse(run.run_definition).scope_id, namespace);
        assert.deepEqual([run.dispatch_reserved, run.physical_start_claimed, settlement.entry_digest, settlement.request_scope_cid,
          settlement.scope_cid, settlement.slot],
        [true, true, digest(attempt.body), entry.request_scope_cid, Buffer.from(scope.body).toString('utf8', 0, 71), entry.slot]);
        assert.match(authority, cid);
        assert.equal(typeof settlement.settled_at, 'string');
        assert(Number.isFinite(Date.parse(settlement.settled_at)));
        const providerBindingCid = retainedRegisteredProvider(project, definition, scope.body, input.body, identity.slotCid, key);
        const roles = ['model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_capture_bundle',
          'model_dispatch_authority', 'model_raw_response', 'model_slot_capture'];
        assert.deepEqual((settlement.evidence as Leaf[]).map(leaf => leaf.role).sort(), roles);
        const evidence = Object.fromEntries(roles.map(role => {
          const leaf = one(role);
          const saved = role === 'model_attempt_outcome' ? savedOutcome
            : read(leaf, role === 'model_raw_response' ? 'model_raw_response_descriptor' : role);
          if (role === 'model_attempt_accounting') {
            const accounting = JSON.parse(saved.text);
            assert.deepEqual([accounting.attempt_cid, accounting.slot_cid, accounting.input_tokens, accounting.output_tokens],
              [identity.attemptCid, identity.slotCid, null, null]);
          }
          return [role, {cid: leaf.cid, holdingCid: leaf.holding_cid, ...(role === 'model_raw_response' ? {descriptor: saved.text} : {})}] as const;
        }));
        const {cid: rawCid, descriptor} = evidence.model_raw_response;
        const holdingCid = digest(Buffer.from(JSON.stringify({
          attempt: 1, attempt_cid: identity.attemptCid, phase: 'entered', role: 'model_raw_response',
          run_definition_cid: definition, scope_cid: settlement.scope_cid, slot_cid: identity.slotCid,
          store_authority_cid: authority, version: 'actql-model-scoped-private-holding/0.1',
        })));
        const raw = read({role: 'model_raw_response', cid: rawCid, holding_cid: holdingCid});
        const [descriptorWire, encoded, ...extra] = raw.text.split('\n');
        assert.deepEqual(extra, []);
        assert.equal(descriptorWire, descriptor);
        assert.equal(encoded, Buffer.from(terminal.responseBody).toString('base64'));
        const facts = JSON.parse(descriptorWire);
        assert.deepEqual([facts.self_cid, facts.attempt_cid, facts.slot_cid, facts.run_definition_cid,
          facts.scope_cid, facts.store_authority_cid, facts.http_status, facts.transport_eof, facts.content_cid, facts.byte_count],
        [rawCid, identity.attemptCid, identity.slotCid, definition, settlement.scope_cid, authority, terminal.status, true,
          digest(Buffer.from(terminal.responseBody)), Buffer.byteLength(terminal.responseBody)]);
        const leaves = Object.fromEntries(Object.entries(evidence).map(([role, {cid, holdingCid}]) => [role, {cid, holdingCid}]));
        return {...identity, terminalFailure: outcome.failure, objects: [savedOutcome.object, raw.object],
          failureJournal: {state: 'SavedFailure', settled: true, settledAt: settlement.settled_at,
            scopeCid: settlement.scope_cid, slotCid: identity.slotCid, attemptCid: identity.attemptCid,
            providerBindingCid, evidence: leaves, raw: {cid: rawCid, contentCid: facts.content_cid,
              byteCount: facts.byte_count, httpStatus: terminal.status, transportEof: true}}};
      }
      const accounting = JSON.parse(read(one('model_attempt_accounting')).text);
      const invocationOriginal = read(one('model_invocation_evidence'));
      const invocation = JSON.parse(invocationOriginal.text);
      assert.deepEqual([accounting.attempt_cid, accounting.slot_cid, invocation.model_call_slot_cid,
        invocation.response_complete, accounting.input_tokens, accounting.output_tokens,
        invocation.input_tokens, invocation.output_tokens],
      [attempt.record_key, original.slot_cid, accounting.slot_cid, true, ...expectedTokens, ...expectedTokens]);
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
