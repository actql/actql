// Independent read-only custody preimage. Journal originals select the exact
// admitted attempt; the product's holding-key helper is deliberately not used.
import assert from 'node:assert/strict';
import {createDecipheriv, createHash} from 'node:crypto';
import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {Client} from '@actql/node';
import {cid} from './installed-infer-fixture.mjs';

export async function cancelPausedModelRun(
  run: Pick<Awaited<ReturnType<Client['attach']>>, 'cancel'>,
  deadline: number,
) {
  const signal = AbortSignal.timeout(Math.max(0, deadline - Date.now()));
  for (;;) {
    signal.throwIfAborted();
    const reply = await run.cancel({signal});
    // The settlement hook keeps the Run paused, but lease renewal can still
    // advance the control revision between the SDK's status and cancel calls.
    if (reply.kind === 'conflict' && reply.reason === 'control_revision') continue;
    assert.ok(reply.kind === 'accepted', `Expected accepted cancellation, got ${JSON.stringify(reply)}`);
    assert.equal(reply.cancellation.kind, 'accepted');
    return reply.cancellation;
  }
}

type Attempt = {
  runDefinitionCid: string; ordinal: number; attemptIndex: number;
  scopeCid: string; slotCid: string; attemptCid: string;
};
export function scopedModelHolding(root: string, runDefinitionCid: string, storeAuthorityCid: string,
  role: string, ordinal = 0) {
  const journal = new DatabaseSync(join(root, 'checkpoints', 'journal',
    'checkpoint-journal.sqlite3'), {readOnly: true});
  let entries: Attempt[];
  try {
    entries = journal.prepare('SELECT entry_json FROM resume_model_attempts WHERE ordinal = ?')
      .all(ordinal).map(row => JSON.parse(row.entry_json as string) as Attempt)
      .filter(entry => entry.runDefinitionCid === runDefinitionCid);
  } finally { journal.close(); }
  assert.equal(entries.length, 1, 'one original physical attempt must own the saved cell');
  const [entry] = entries;
  assert.equal(entry.ordinal, ordinal);
  assert.equal(entry.attemptIndex, 1);
  return holdingCid(runDefinitionCid, storeAuthorityCid, entry.scopeCid, entry.slotCid, entry.attemptCid, role);
}

function holdingCid(runDefinitionCid: string, storeAuthorityCid: string, scope: string, slot: string,
  attempt: string, role: string) {
  return cid({version: 'actql-model-scoped-private-holding/0.1',
    run_definition_cid: runDefinitionCid, store_authority_cid: storeAuthorityCid,
    scope_cid: scope, slot_cid: slot, attempt_cid: attempt, attempt: 1, phase: 'settled', role});
}

export function readCombinedModelEvidenceFile(root: string, holding: string, reference: Uint8Array): Buffer {
  const encoded = Buffer.from(reference);
  assert.equal(encoded.length, 68, 'only the file extent and digest are recorded in SQLite');
  const input = /^captured-input:sha256:([0-9a-f]{64}):sha256:([0-9a-f]{64})$/u.exec(holding);
  const leaf = /^sha256:([0-9a-f]{64})$/u.exec(holding);
  assert.ok(input ?? leaf);
  const name = input === null ? `leaf-${leaf![1]}` : `input-${input[1]}-${input[2]}`;
  const envelope = readFileSync(join(root, 'results', '.model-evidence', name));
  assert.equal(envelope.length, encoded.readUInt32LE(0));
  assert.equal(createHash('sha256').update(envelope).digest('hex'), encoded.toString('ascii', 4));
  return envelope;
}

export function readCombinedModelEvidence(root: string, run: string, store: string, roles: readonly string[],
  storage: 'file' | 'adopted' = 'file') {
  for (const path of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
    'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3']) {
    assert.equal(existsSync(join(root, path)), false, `unexpected legacy SQLite: ${path}`);
  }
  const db = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const point = db.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    const parse = (body: unknown) => JSON.parse(Buffer.from(body as Uint8Array).toString('utf8'));
    const settlements = db.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_model_call_settlements'")
      .all().map(row => ({row, settlement: parse(row.body)}))
      .filter(({settlement}) => settlement.run_definition_cid === run && settlement.slot === 0);
    assert.equal(settlements.length, 1, 'one original physical attempt must own the saved cells');
    const [{row, settlement}] = settlements;
    assert.equal(row.revision, 0);
    assert.equal(settlement.attempt_cid, row.record_key);
    assert.equal(JSON.parse(settlement.store_binding)[1], store);
    const original = point.get('client_model_call_originals', settlement.attempt_cid)!;
    assert.equal(original.revision, 0);
    assert.equal(`sha256:${createHash('sha256').update(original.body as Uint8Array).digest('hex')}`, settlement.entry_digest);
    const entry = parse(original.body);
    const attempt = JSON.parse(entry.attempt);
    assert.equal(entry.run_definition_cid, run);
    assert.equal(entry.slot, 0);
    assert.equal(attempt.attempt, 1);
    assert.equal(attempt.self_cid, settlement.attempt_cid);
    const references = db.prepare(`SELECT record_key, body FROM actql_records WHERE namespace = 'model_evidence_custody'
      AND record_key NOT LIKE '%/continuation'`).all();
    if (storage === 'adopted') {
      const reservations = db.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' AND reservation_key LIKE 'model-evidence:%'
        ORDER BY reservation_key`).all();
      assert.deepEqual(reservations.map(row => [row.reservation_key, row.reserved_bytes, row.reserved_objects]),
        references.map(({record_key, body}) => {
          assert(body instanceof Uint8Array);
          return ['model-evidence:' + record_key, body.byteLength, 1];
        }).sort((left, right) => String(left[0]).localeCompare(String(right[0]))));
    } else {
      const reservation = db.prepare(`SELECT reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'model_evidence_custody' AND reservation_key = 'store'`).get();
      assert.equal(reservation?.reserved_objects, references.length);
      assert.equal(reservation?.reserved_bytes, references.reduce((bytes, cell) => {
        assert(cell.body instanceof Uint8Array);
        return bytes + Buffer.from(cell.body).readUInt32LE(0);
      }, 0));
    }
    const key = readFileSync(join(root, storage === 'adopted' ? 'state' : 'checkpoints', 'private-evidence.key'));
    try {
      return new Map(roles.map(role => {
        const matches = settlement.evidence.filter((evidence: {role: string}) => evidence.role === role);
        assert.equal(matches.length, 1);
        const [reference] = matches;
        const holding = holdingCid(run, store, settlement.scope_cid, attempt.slot_cid, attempt.self_cid, role);
        assert.equal(reference.holding_cid, holding);
        const stored = point.get('model_evidence_custody', holding)!;
        assert.equal(stored.revision, 0);
        assert(stored.body instanceof Uint8Array);
        const envelope = parse(storage === 'adopted' ? stored.body :
          readCombinedModelEvidenceFile(root, holding, stored.body));
        assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
        const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
        decipher.setAAD(Buffer.from(`${envelope.version}\0${role}\0${reference.cid}`));
        decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
        const identityField = role === 'model_capture_bundle' ? 'bundle_cid' : 'self_cid';
        const {[identityField]: identity, ...evidence} = parse(Buffer.concat([
          decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]));
        assert.equal(identity, reference.cid);
        assert.equal(cid(evidence), reference.cid);
        return [role, evidence] as const;
      }));
    } finally { key.fill(0); }
  } finally { db.close(); }
}
