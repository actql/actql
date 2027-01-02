import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {readRunSourceCustody} from './committed-model-settlement.fixture.mjs';

const cid = /^sha256:[0-9a-f]{64}$/u;
const digest = (bytes: Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
const text = (body: Uint8Array) => Buffer.from(body).toString('utf8');
type Original = {runId: string; ref: {runDefinitionCid: string}; summary: {checkpointCid: string}};

function recordReader(db: DatabaseSync) {
  const point = db.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
  return (namespace: string, key: string) => {
    const row = point.get(namespace, key);
    assert(row && row.body instanceof Uint8Array, namespace);
    return {revision: Number(row.revision), body: row.body};
  };
}

// Two successive Model Units each own their two slots, even when their
// Requests use the same Run. Preserve the physical settlements across close.
function originalSettlements(db: DatabaseSync, read: ReturnType<typeof recordReader>,
  definition: string, request: string) {
  const rows = db.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'client_model_call_settlements'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? ORDER BY record_key`).all(definition);
  assert.equal(rows.length, 4);
  const scope = read('client_model_call_ordinals', definition);
  assert.equal(scope.revision, 0);
  const units = new Map<string, number>();
  const originals = rows.map(row => {
    assert(row.body instanceof Uint8Array && row.revision === 0);
    const settled = JSON.parse(text(row.body));
    const attempt = String(row.record_key);
    assert.match(attempt, cid);
    assert.equal(settled.attempt_cid, attempt);
    assert.match(settled.scope_cid, cid);
    assert.equal(settled.request_scope_cid, request);
    assert([0, 1].includes(Number(settled.slot)));
    const slot = read('client_model_call_ordinals', settled.scope_cid + ':' + settled.slot);
    const entry = read('client_model_call_originals', attempt);
    assert.equal(slot.revision, 0);
    assert.equal(text(slot.body), attempt);
    assert.equal(entry.revision, 0);
    assert.equal(digest(entry.body), settled.entry_digest);
    const body = JSON.parse(text(entry.body));
    assert.equal(body.slot, settled.slot);
    assert.equal(body.run_definition_cid, definition);
    assert.equal(body.request_scope_cid, request);
    assert(settled.evidence.some(({role}: {role: string}) => role === 'model_slot_capture'));
    units.set(settled.scope_cid, (units.get(settled.scope_cid) ?? 0) +
      slot.body.byteLength + entry.body.byteLength + row.body.byteLength);
    return {attempt, sha256: digest(row.body)};
  });
  assert.equal(units.size, 2);
  assert(units.has(text(scope.body)));
  for (const [unit, bytes] of units) {
    const reservation = db.prepare(`SELECT reserved_bytes, reserved_objects FROM actql_capacity
      WHERE namespace = 'client_model_call_originals' AND reservation_key = ?`).get(unit);
    assert.equal(reservation?.reserved_objects, 4);
    assert.equal(reservation.reserved_bytes, bytes + (unit === text(scope.body) ? scope.body.byteLength : 0));
  }
  return originals;
}

export function observeRunSourceRetirement(db: DatabaseSync, definition: string) {
  const run = db.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.source_progress') AS progress
    FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
    LIMIT 2`).all(definition);
  assert.equal(run.length, 1);
  return observeSourceRetirement(db, recordReader(db), definition, run[0].progress);
}

function observeSourceRetirement(db: DatabaseSync, read: ReturnType<typeof recordReader>,
  definition: string, progress: unknown) {
  assert(typeof progress === 'string');
  const positions: unknown[][] = JSON.parse(progress);
  assert(Array.isArray(positions));
  const selected = readRunSourceCustody(db, definition);
  assert.equal(selected.length, positions.length);
  const sources = selected.flatMap<{key: string; ciphertext: string | null}>(({slot, key, reservationKey, holding, capacity}) => {
    const position = positions[slot];
    assert(Array.isArray(position));
    if (position.length !== 6 || position[3] !== 'received') {
      assert.equal(holding, undefined);
      assert.equal(capacity, undefined);
      return [];
    }
    assert(typeof position[4] === 'string');
    assert.match(position[4], cid);
    assert.equal(typeof position[5], 'string');
    assert.match(position[5] as string, /^[1-9][0-9]*$/u);
    if (holding === undefined) {
      assert.equal(capacity, undefined);
      return [{key: reservationKey, ciphertext: null}];
    }
    assert.equal(holding.revision, 0);
    assert(typeof holding.bytes === 'number' && holding.bytes > 0);
    assert.deepEqual({...capacity}, {bytes: holding.bytes, objects: 1});
    const original = read('model_evidence_custody', key);
    return [{key: reservationKey, ciphertext: digest(original.body)}];
  });
  assert(sources.length > 0, 'Expected an original Source body to retire');
  const progressDigest = digest(Buffer.from(progress));
  const marker = db.prepare(`SELECT revision, body FROM actql_records
    WHERE namespace = 'model_run_source_retirement' AND record_key = ?`).get(definition);
  if (marker !== undefined) {
    assert(marker.body instanceof Uint8Array);
    assert.equal(marker.revision, 0);
    assert.equal(text(marker.body), progressDigest.slice(7));
  }
  return {progressDigest, retired: marker !== undefined, sources};
}

export function observeEffectInputRetirement(installation: string, original: Original, material?: string,
  refusedResolution?: string) {
  const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    db.exec('BEGIN');
    const read = recordReader(db);
    const definition = original.ref.runDefinitionCid, checkpoint = original.summary.checkpointCid;
    const runs = db.prepare(`SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).all(definition);
    assert.equal(runs.length, 1);
    const run = runs[0]!;
    assert(run.body instanceof Uint8Array);
    const request = String(run.record_key);
    const record = JSON.parse(text(run.body));
    assert.equal(JSON.parse(record.run_definition).run_id, original.runId);
    const saved = JSON.parse(record.checkpoint);
    assert.equal(JSON.parse(saved.checkpoint).checkpoint_cid, checkpoint);
    const state = JSON.parse(saved.state);
    assert.equal(state.run_id, original.runId);
    assert.equal(state.result_available, false);
    if (refusedResolution !== undefined) {
      assert.match(refusedResolution, cid);
      assert.equal(state.status, 'failed');
      assert.equal(saved.resolution_cid, refusedResolution);
      assert.deepEqual(saved.effect_ledger, []);
      assert.deepEqual(saved.unknown_effects, []);
    }
    let cancelId: string | undefined;
    if (state.status === 'cancelled') {
      const index = record.cancellation_head;
      const cancellation = JSON.parse(text(read('client_cancellations', index.record_key).body));
      assert.equal(cancellation.action, 'accepted');
      assert.equal(typeof cancellation.cancel_id, 'string');
      assert.equal(Number(cancellation.expected_revision) + 1, run.revision);
      cancelId = cancellation.cancel_id;
      assert.equal(cancellation.run_definition, record.run_definition);
      assert.equal(cancellation.request, record.request);
      assert.equal(Number(cancellation.observed_revision), run.revision);
      assert.equal(cancellation.observed_revision, index.observed_revision);
      assert.equal(saved.resolution_cid, null);
      assert.deepEqual(saved.effect_ledger, []);
    } else assert.equal(record.cancellation_head, null);
    const settlements = originalSettlements(db, read, definition, request);
    if (material === undefined) {
      const owners = db.prepare(`SELECT record_key FROM actql_records
        WHERE namespace = 'effect_result_payload_owner' AND revision = 0
          AND json_extract(CAST(body AS TEXT), '$[1]') = ?
          AND json_extract(CAST(body AS TEXT), '$[2]') = ?
          AND json_extract(CAST(body AS TEXT), '$[3]') = ?`).all(definition, request, checkpoint);
      assert.equal(owners.length, 1);
      material = String(owners[0]!.record_key);
    }
    assert.match(material, cid);
    const owner = read('effect_result_payload_owner', material);
    const payload = read('publication_payload', material);
    const body = JSON.parse(text(payload.body));
    const binding = JSON.parse(body.request_json);
    assert.equal(binding.material_generation_cid, material);
    assert.equal(Number(binding.row_count), 2);
    const bytes = Number(binding.max_bytes);
    assert(Number.isSafeInteger(bytes) && bytes > 0);
    assert.equal(Number(body.actual_bytes), bytes);
    if (body.state === 'reclaimed') {
      assert.equal(owner.revision, 1);
      assert.equal(text(owner.body), 'retired');
    } else {
      assert.equal(owner.revision, 0);
      assert.deepEqual(JSON.parse(text(owner.body)), ['actql-native-effect-result-payload-owner/0.1',
        definition, request, checkpoint, body.request_cid]);
    }
    const allocation = text(read('publication_payload_allocation', material).body).split('|')[0]!;
    assert.match(allocation, /^alloc-[0-9a-f]{64}-[0-9]+$/u);
    const generation = join(installation, 'results', 'payload-' + material.slice(7));
    const generationPresent = existsSync(generation), allocationPresent = existsSync(join(installation, 'results', allocation));
    if (body.state === 'sealed') {
      const raw = readFileSync(generation);
      assert.equal(raw.byteLength, bytes);
      assert.equal(digest(raw), body.physical_digest);
      assert(allocationPresent);
    }
    const reservations = db.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
      WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all().map(row => ({
      key: String(row.reservation_key), bytes: Number(row.reserved_bytes), objects: Number(row.reserved_objects)}));
    const capturedContent = reservations.filter(row => row.key.startsWith('captured-content:')).map(({key}) => {
      const holding = key.slice('captured-content:'.length);
      assert.match(holding, cid);
      const original = read('captured_content', holding);
      const file = readFileSync(join(installation, 'results', 'captured-content-' + holding.slice(7)));
      return {key, revision: original.revision, record: digest(original.body), body: digest(file)};
    });
    assert(capturedContent.length > 0, 'Expected unrelated captured Content');
    const sourceRetirement = observeSourceRetirement(db, read, definition, record.source_progress);
    const held = reservations.find(row => row.key === material);
    if (body.state !== 'reclaimed') assert.deepEqual(held, {key: material, bytes, objects: 1});
    const custody: {key: string; digest: string}[] = [];
    for (const role of ['capture', 'checkpoint', 'continuation', 'preview', 'review']) {
      const records = db.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ?')
        .all('effect_' + role + '_custody');
      // The fixture has one Effect. Its capture and private continuations
      // must retire together, and no other reservation may disappear.
      for (const row of records) {
        assert(row.body instanceof Uint8Array);
        const key = 'effect-' + role + ':' + row.record_key;
        if (role === 'capture') assert.equal(row.record_key, binding.publication_attempt_cid);
        else if (role !== 'preview') assert.equal(row.record_key, checkpoint);
        assert.deepEqual(reservations.find(value => value.key === key), {key, bytes: row.body.byteLength, objects: 1});
        custody.push({key, digest: digest(row.body)});
      }
    }
    return {identity: {definition, request, checkpoint, material, allocation, bytes,
        requestCid: body.request_cid, physicalDigest: body.physical_digest, settlements},
      runStatus: state.status, runRevision: Number(run.revision), cancelId,
      state: body.state, payloadRevision: payload.revision, generationPresent, allocationPresent,
      custody, reservations, capturedContent, sourceRetirement};
  } finally {db.close();}
}

type Custody = ReturnType<typeof observeEffectInputRetirement>;

export function assertHeldEffectInput(before: Custody) {
  assert.equal(before.state, 'sealed');
  assert.equal(before.generationPresent, true);
  assert.equal(before.allocationPresent, true);
  assert.equal(before.sourceRetirement.retired, false);
  assert(before.sourceRetirement.sources.every(({ciphertext}) => ciphertext !== null));
  assert.equal(before.custody.length, 5);
  assert.equal(new Set(before.custody.map(row => row.key.split(':')[0])).size, 5);
}

export function assertRunSourcesRetired(before: ReturnType<typeof observeRunSourceRetirement>,
  after: ReturnType<typeof observeRunSourceRetirement>) {
  assert.equal(before.retired, false);
  assert(before.sources.every(({ciphertext}) => ciphertext !== null));
  const {progressDigest, sources} = before;
  assert.deepEqual(after, {
    progressDigest, retired: true, sources: sources.map(({key}) => ({key, ciphertext: null})),
  });
}

export function assertEffectInputRetired(before: Custody, after: Custody, refusedRevision?: number) {
  assert.ok(before.state === 'sealed' || before.state === 'reclaiming');
  if (refusedRevision !== undefined) {
    assert.equal(before.runStatus, 'waiting_checkpoint');
    assert.ok(refusedRevision > before.runRevision);
    assert.equal(after.runStatus, 'failed');
    assert.equal(after.runRevision, refusedRevision);
  } else {
    assert.equal(after.runStatus, before.runStatus);
    assert.equal(after.runRevision, before.runRevision);
  }
  assert.equal(after.cancelId, before.cancelId);
  assert.deepEqual(after.identity, before.identity);
  assert.equal(after.state, 'reclaimed');
  assert.equal(after.payloadRevision, before.payloadRevision + (before.state === 'sealed' ? 2 : 1));
  assert.equal(after.generationPresent, false);
  assert.equal(after.allocationPresent, false);
  assert.deepEqual(after.custody, []);
  assertRunSourcesRetired(before.sourceRetirement, after.sourceRetirement);
  assert.deepEqual(after.capturedContent, before.capturedContent);
  const released = new Set([before.identity.material, ...before.custody.map(row => row.key),
    ...before.sourceRetirement.sources.map(row => row.key)]);
  assert.deepEqual(after.reservations, before.reservations.filter(row => !released.has(row.key)));
}
