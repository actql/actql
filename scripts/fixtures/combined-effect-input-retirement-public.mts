// Run against a separately installed candidate and a completed Effect kept by
// an earlier distribution using the SQLite Store owner. Keep the existing
// installation path so its saved device and inode observations still apply.
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join, resolve} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';

type Recorder = {
  DatabaseSync: typeof DatabaseSync;
  registerSqliteOpenRecorder(): {deregister(): void};
  observeCombinedRunJournal(root: string): () => {combined: number; legacy: number};
};
type PublicClient = {
  attach(ref: unknown): Promise<{status(): Promise<{run_id: string; status: string}>}>;
  close(): Promise<void>;
};

const [consumerPath, handoffPath, material] = process.argv.slice(2);
assert.ok(consumerPath && handoffPath && /^sha256:[0-9a-f]{64}$/u.test(material ?? ''),
  'usage: combined-effect-input-retirement-public.mjs <consumer> <handoff directory> <material CID>');
const consumer = resolve(consumerPath);
const handoff = resolve(handoffPath);
const installation = join(handoff, '.actql');
const database = join(installation, 'state', 'client.sqlite3');
const original = JSON.parse(readFileSync(join(handoff, 'handoff.json'), 'utf8')) as
  {ref: unknown; runId: string};

let readingProbe = false;
function snapshot() {
  readingProbe = true;
  const db = new DatabaseSync(database, {readOnly: true});
  try {
    const point = db.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
    function observe(namespace: string) {
      const row = point.get(namespace, material);
      assert.ok(row && row.body instanceof Uint8Array);
      return {revision: row.revision, body: Buffer.from(row.body).toString('utf8')};
    }
    const allocation = observe('publication_payload_allocation').body.split('|')[0];
    const payload = observe('publication_payload');
    const custody = observe('effect_source_custody');
    const reservation = db.prepare(
      "SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?",
    ).get(material);
    return {
      state: (JSON.parse(payload.body) as {state: string}).state,
      payloadRevision: payload.revision,
      completed: (JSON.parse(custody.body) as {cleanup_complete: boolean}).cleanup_complete,
      custodyRevision: custody.revision,
      reservation: reservation === undefined ? null : {...reservation},
      generationPresent: existsSync(join(installation, 'results', 'payload-' + material.slice(7))),
      allocationPresent: existsSync(join(installation, 'results', allocation)),
      capacity: {...db.prepare(
        "SELECT SUM(reserved_bytes) AS bytes, SUM(reserved_objects) AS objects FROM actql_capacity WHERE namespace = 'publication_payload'",
      ).get()},
    };
  } finally {
    db.close();
    readingProbe = false;
  }
}

const before = snapshot();
assert.deepEqual(before.reservation, {bytes: 742, objects: 1});
assert.equal(before.state, 'sealed');
assert.equal(before.completed, false);
assert.equal(before.generationPresent, true);
assert.equal(before.allocationPresent, true);

const recorder = await import(new URL('../../adapters/host-node/fixtures/sqlite-open-record.fixture.mjs',
  import.meta.url).href) as Recorder;
const builtinSqlite = process.getBuiltinModule('node:sqlite');
const builtinDatabase = builtinSqlite.DatabaseSync;
const registration = recorder.registerSqliteOpenRecorder();
builtinSqlite.DatabaseSync = recorder.DatabaseSync;
syncBuiltinESMExports();
const openedDatabases = recorder.observeCombinedRunJournal(installation);

let phase: 'cold' | 'close' = 'cold';
const pages = {cold: 0, close: 0};
const points = {cold: 0, close: 0};
const originalIterate = StatementSync.prototype.iterate;
const originalGet = StatementSync.prototype.get;
const isCustody = (args: readonly unknown[]) => args.includes('effect_source_custody') ||
  (args.length === 1 && args[0] !== null && typeof args[0] === 'object' &&
    Object.values(args[0]).includes('effect_source_custody'));
StatementSync.prototype.iterate = function(this: StatementSync, ...args: unknown[]) {
  if (!readingProbe && isCustody(args) && /ORDER BY (?:actql_records\.)?record_key LIMIT \?/u.test(this.sourceSQL)) pages[phase]++;
  return Reflect.apply(originalIterate, this, args);
};
StatementSync.prototype.get = function(this: StatementSync, ...args: unknown[]) {
  if (!readingProbe && isCustody(args) && this.sourceSQL.includes('record_key = ?')) points[phase]++;
  return Reflect.apply(originalGet, this, args);
};

const initialDirectory = process.cwd();
let afterCold: ReturnType<typeof snapshot> | undefined;
let dbOpens: ReturnType<typeof openedDatabases>;
try {
  const {connect} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href) as
    {connect(options: unknown): Promise<PublicClient>};
  process.chdir(handoff);
  const client = await connect({mode: 'local', installation: {directory: installation}, profile: 'mock'});
  try {
    const state = await (await client.attach(original.ref)).status();
    assert.equal(state.run_id, original.runId);
    assert.equal(state.status, 'failed');
    afterCold = snapshot();
  } finally {
    phase = 'close';
    await client.close();
  }
  dbOpens = openedDatabases();
} finally {
  process.chdir(initialDirectory);
  StatementSync.prototype.iterate = originalIterate;
  StatementSync.prototype.get = originalGet;
  registration.deregister();
  builtinSqlite.DatabaseSync = builtinDatabase;
  syncBuiltinESMExports();
}
const afterClose = snapshot();
assert.ok(afterCold);
assert.equal(afterCold.state, 'reclaimed');
assert.equal(afterCold.completed, true);
assert.equal(afterCold.reservation, null);
assert.equal(afterCold.generationPresent, false);
assert.equal(afterCold.allocationPresent, false);
assert.equal(afterCold.payloadRevision, Number(before.payloadRevision) + 2);
assert.equal(afterCold.custodyRevision, Number(before.custodyRevision) + 1);
assert.equal(afterCold.capacity.bytes, Number(before.capacity.bytes) - 742);
assert.equal(afterCold.capacity.objects, Number(before.capacity.objects) - 1);
assert.deepEqual(afterClose, afterCold);
assert.deepEqual(pages, {cold: 1, close: 1});
console.log(JSON.stringify({before, afterCold, afterClose, pages, points, dbOpens}));
