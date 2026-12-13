import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

function readEffectInput(db: DatabaseSync, installation: string, key?: string,
  custodyExpected: 'present' | 'retired' = 'present') {
  const material = key ?? (() => {
    const originals = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'effect_source_custody' AND revision = 0").all();
    assert.equal(originals.length, 1, 'this fixture produces one unshared holding');
    assert.equal(typeof originals[0]!.record_key, 'string');
    return originals[0]!.record_key as string;
  })();
  assert.match(material, /^sha256:[0-9a-f]{64}$/u);
  const point = db.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
  function observe(namespace: string) {
    const row = point.get(namespace, material);
    assert.ok(row && row.body instanceof Uint8Array, namespace);
    return {revision: Number(row.revision), body: Buffer.from(row.body).toString('utf8')};
  }
  const allocation = observe('publication_payload_allocation').body.split('|')[0]!;
  assert.match(allocation, /^alloc-[0-9a-f]{64}-[0-9]+$/u);
  const payload = observe('publication_payload');
  const payloadBody = JSON.parse(payload.body) as {state: string; request_json: string};
  const custodyRow = point.get('effect_source_custody', material);
  if (custodyExpected === 'retired') assert.equal(custodyRow, undefined, 'retired Effect input custody is absent');
  else assert.ok(custodyRow && custodyRow.body instanceof Uint8Array, 'Effect input custody is present before retirement');
  const custody = custodyRow === undefined ? null :
    JSON.parse(Buffer.from(custodyRow.body as Uint8Array).toString('utf8')) as {cleanup_complete: boolean; run_definition: string};
  const reservation = db.prepare(
    "SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?",
  ).get(material);
  const capacity = db.prepare(
    "SELECT SUM(reserved_bytes) AS bytes, SUM(reserved_objects) AS objects FROM actql_capacity WHERE namespace = 'publication_payload'",
  ).get()!;
  const input = {
    material,
    allocation,
    state: payloadBody.state,
    payloadRevision: payload.revision,
    completed: custody?.cleanup_complete ?? null,
    custodyRevision: custodyRow === undefined ? null : Number(custodyRow.revision),
    reservation: reservation === undefined ? null : {bytes: Number(reservation.bytes), objects: Number(reservation.objects)},
    generationPresent: existsSync(join(installation, 'results', 'payload-' + material.slice(7))),
    allocationPresent: existsSync(join(installation, 'results', allocation)),
    capacity: {bytes: Number(capacity.bytes), objects: Number(capacity.objects)},
  };
  return {input, custody, payloadBody};
}

export function observeEffectInput(installation: string, key?: string) {
  const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
  try {return readEffectInput(db, installation, key).input;}
  finally {db.close();}
}

export function observeEffectInputRetirement(installation: string, key?: string,
  custodyExpected: 'present' | 'retired' = 'present') {
  const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const {input, custody, payloadBody} = readEffectInput(db, installation, key, custodyExpected);
    const runId = custody === null ? null : JSON.parse(custody.run_definition).run_id;
    const capture = runId === null ? undefined : db.prepare(
      "SELECT record_key FROM actql_records WHERE namespace = 'effect_capture_custody' AND substr(record_key, 1, 37) = ?",
    ).get(runId + ':');
    const checkpoint = capture === undefined ? null : String(capture.record_key).slice(37);
    const continuations = db.prepare(
      "SELECT record_key FROM actql_records WHERE namespace = 'effect_continuation_custody' ORDER BY record_key",
    ).all().map(row => String(row.record_key));
    const reservations = db.prepare(
      "SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity WHERE namespace = 'publication_payload' ORDER BY reservation_key",
    ).all().map(row => ({key: String(row.reservation_key), bytes: Number(row.reserved_bytes), objects: Number(row.reserved_objects)}));
    const attempt = JSON.parse(payloadBody.request_json).publication_attempt_cid;
    const attemptPayloads = db.prepare(`
      SELECT record_key, json_extract(CAST(body AS TEXT), '$.state') AS state FROM actql_records
      WHERE namespace = 'publication_payload'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.request_json'), '$.publication_attempt_cid') = ?
      ORDER BY record_key`
    ).all(attempt).map(row => ({key: String(row.record_key), state: String(row.state)}));
    return {...input, checkpoint, continuations, reservations, attemptPayloads};
  } finally { db.close(); }
}

export function assertEffectInputRetired(before: ReturnType<typeof observeEffectInputRetirement>, after: typeof before) {
  assert.ok(before.state === 'sealed' || before.state === 'reclaiming');
  assert.equal(before.completed, false);
  assert.deepEqual(before.reservation, {bytes: 742, objects: 1});
  assert.equal(before.generationPresent, true);
  assert.equal(before.allocationPresent, true);
  assert.equal(after.material, before.material);
  assert.equal(after.allocation, before.allocation);
  assert.equal(after.state, 'reclaimed');
  assert.equal(after.payloadRevision, before.payloadRevision + (before.state === 'sealed' ? 2 : 1));
  assert.equal(after.custodyRevision, null);
  assert.equal(after.reservation, null);
  assert.equal(after.generationPresent, false);
  assert.equal(after.allocationPresent, false);
  assertRetiredEffectInputCapacity(before, after);
}

export function assertRetiredEffectInputCapacity(before: ReturnType<typeof observeEffectInputRetirement>, after: typeof before) {
  const {checkpoint} = before;
  assert.ok(checkpoint && before.continuations.includes(checkpoint));
  assert.deepEqual(after.continuations, before.continuations.filter(cid => cid !== checkpoint));
  const continuation = 'effect-continuation:' + checkpoint;
  assert.ok(before.reservations.some(row => row.key === continuation && row.bytes > 0 && row.objects === 1));
  const released = new Set([before.material, continuation]);
  // The unsent Run also releases upstream payloads. Account for those only
  // when the same publication attempt records their completed reclamation.
  for (const payload of before.attemptPayloads) {
    if (payload.state !== 'reclaimed' &&
        after.attemptPayloads.some(row => row.key === payload.key && row.state === 'reclaimed')) {
      released.add(payload.key);
    }
  }
  assert.deepEqual(after.reservations, before.reservations.filter(row => !released.has(row.key)));
}
