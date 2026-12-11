import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

export function observeEffectInput(installation: string, key?: string) {
  const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
  try {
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
      assert.ok(row && row.body instanceof Uint8Array);
      return {revision: Number(row.revision), body: Buffer.from(row.body).toString('utf8')};
    }
    const allocation = observe('publication_payload_allocation').body.split('|')[0]!;
    assert.match(allocation, /^alloc-[0-9a-f]{64}-[0-9]+$/u);
    const payload = observe('publication_payload');
    const custody = observe('effect_source_custody');
    const reservation = db.prepare(
      "SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?",
    ).get(material);
    const capacity = db.prepare(
      "SELECT SUM(reserved_bytes) AS bytes, SUM(reserved_objects) AS objects FROM actql_capacity WHERE namespace = 'publication_payload'",
    ).get()!;
    return {
      material,
      allocation,
      state: (JSON.parse(payload.body) as {state: string}).state,
      payloadRevision: payload.revision,
      completed: (JSON.parse(custody.body) as {cleanup_complete: boolean}).cleanup_complete,
      custodyRevision: custody.revision,
      reservation: reservation === undefined ? null : {bytes: Number(reservation.bytes), objects: Number(reservation.objects)},
      generationPresent: existsSync(join(installation, 'results', 'payload-' + material.slice(7))),
      allocationPresent: existsSync(join(installation, 'results', allocation)),
      capacity: {bytes: Number(capacity.bytes), objects: Number(capacity.objects)},
    };
  } finally { db.close(); }
}

export function assertEffectInputRetired(before: ReturnType<typeof observeEffectInput>, after: typeof before) {
  assert.ok(before.state === 'sealed' || before.state === 'reclaiming');
  assert.equal(before.completed, false);
  assert.deepEqual(before.reservation, {bytes: 742, objects: 1});
  assert.equal(before.generationPresent, true);
  assert.equal(before.allocationPresent, true);
  assert.deepEqual(after, {
    material: before.material,
    allocation: before.allocation,
    state: 'reclaimed',
    payloadRevision: before.payloadRevision + (before.state === 'sealed' ? 2 : 1),
    completed: true,
    custodyRevision: before.custodyRevision + 1,
    reservation: null,
    generationPresent: false,
    allocationPresent: false,
    capacity: {bytes: before.capacity.bytes - 742, objects: before.capacity.objects - 1},
  });
}
