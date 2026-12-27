// Exercise a separately installed public Host against a retained root without
// changing its location or the identity of any owned file.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, unlinkSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join, resolve} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';
import {assertEffectInputRetired, observeEffectInputRetirement} from './observe-effect-input-retirement.mjs';

type PublicClient = {
  close(): Promise<void>;
};
type Recorder = {
  DatabaseSync: typeof DatabaseSync;
  registerSqliteOpenRecorder(): {deregister(): void};
  observeCombinedRunJournal(root: string): () => {combined: number; legacy: number};
};

const [consumerPath, handoffPath, material] = process.argv.slice(2);
assert.ok(consumerPath && handoffPath && /^sha256:[0-9a-f]{64}$/u.test(material ?? ''));
const handoff = resolve(handoffPath);
const installation = join(handoff, '.actql');
const recorder = await import(new URL('./sqlite-open-record.fixture.mjs', import.meta.url).href) as Recorder;
const builtinSqlite = process.getBuiltinModule('node:sqlite');
const builtinDatabase = builtinSqlite.DatabaseSync;
const registration = recorder.registerSqliteOpenRecorder();
builtinSqlite.DatabaseSync = recorder.DatabaseSync;
syncBuiltinESMExports();
const openedDatabases = recorder.observeCombinedRunJournal(installation);
const {connect} = await import(pathToFileURL(join(resolve(consumerPath), 'node_modules/@actql/node/index.mjs')).href) as
  {connect(options: unknown): Promise<PublicClient>};
const open = () => connect({mode: 'local', installation: {directory: installation}, profile: 'mock'});
const original = JSON.parse(readFileSync(join(handoff, 'handoff.json'), 'utf8'));
const observe = () => observeEffectInputRetirement(installation, original, material);
const before = observe();
assert.equal(before.runStatus, 'cancelled');
assert.equal(before.state, 'reclaiming');

const databaseFile = join(installation, 'state', 'client.sqlite3');
function database<T>(work: (db: DatabaseSync) => T): T {
  const db = new DatabaseSync(databaseFile);
  try {
    db.exec('BEGIN IMMEDIATE');
    const value = work(db);
    db.exec('COMMIT');
    return value;
  } finally {db.close();}
}

// The installed Host selects checkpoint locators. It must not scan the
// history of retired generations or unrelated published result owners.
async function withReads() {
  const counts = {locators: [] as string[], owners: 0, published: 0, runs: 0};
  const iterate = StatementSync.prototype.iterate;
  StatementSync.prototype.iterate = function(this: StatementSync, ...args: unknown[]) {
    const cursor = Reflect.apply(iterate, this, args) as ReturnType<typeof iterate>;
    const operands = args[0] !== null && typeof args[0] === 'object' ? Object.values(args[0]) : args;
    if (operands.includes('client_checkpoint_id_index') && /record_key\s*>\s*\?/u.test(this.sourceSQL)) {
      const next = cursor.next.bind(cursor);
      cursor.next = () => {
        const row = next();
        if (!row.done) {
          const key = Array.isArray(row.value) ? row.value[0] : row.value.record_key;
          assert.equal(typeof key, 'string');
          counts.locators.push(key);
        }
        return row;
      };
    }
    if (operands.includes('effect_result_payload_owner')) counts.owners++;
    if (operands.includes('public_index')) counts.published++;
    if (operands.includes('client_runs')) counts.runs++;
    return cursor;
  };
  try {
    const client = await open();
    await client.close();
  } finally {StatementSync.prototype.iterate = iterate;}
  return counts;
}

const initialDirectory = process.cwd();
try {
  process.chdir(handoff);
  const {ref} = original;
  const sha = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const fakeKey = (id: number) => 'sha256:' + id.toString(16).padStart(64, '0');
  const history = database(db => {
    const run = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?")
      .get(before.identity.request);
    assert(run?.body instanceof Uint8Array);
    const definition = JSON.parse(JSON.parse(Buffer.from(run.body).toString('utf8')).run_definition);
    assert.equal(definition.run_definition_cid, ref.runDefinitionCid);
    delete definition.run_definition_cid;
    const locator = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_checkpoint_id_index'").all();
    assert.equal(locator.length, 1);
    return {definition, key: String(locator[0]!.record_key)};
  });
  const reads: {retired: number; published: number; observed: Awaited<ReturnType<typeof withReads>>}[] = [];
  const publishedKeys: string[] = [];
  let inserted = 0;
  for (const count of [0, 100, 1000]) {
    database(db => {
      const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?, ?, ?)');
      for (let id = inserted; id < count; id++) {
        insert.run('effect_result_payload_owner', fakeKey(1000 + id), 1, Buffer.from('retired'));
        const definition = 'sha256:' + sha({...history.definition, run_id: fakeKey(3000 + id)});
        const key = sha({authority_scope_cid: ref.authorityScopeCid, namespace_id: ref.namespaceId,
          run_definition_cid: definition, version: 'actql-public-index-key/0.1'});
        // No saved Run body for these unrelated publication pointers.
        insert.run('effect_result_payload_owner', fakeKey(5000 + id), 0, Buffer.from(JSON.stringify([
          'actql-native-effect-result-payload-owner/0.1', definition, fakeKey(7000 + id),
          fakeKey(9000 + id), fakeKey(11000 + id)])));
        insert.run('public_index', key, 0, Buffer.from('sha256:' + '3'.repeat(64)));
        publishedKeys.push(key);
      }
    });
    inserted = count;
    const observed = await withReads();
    assert.deepEqual(observed.locators, [history.key]);
    assert(observed.runs > 0 && observed.owners > 0 && observed.published > 0);
    if (reads.length) assert.deepEqual(observed, reads[0]!.observed);
    reads.push({retired: count, published: count, observed});
    assert.deepEqual(observe(), before);
  }

  // Stop a real page on its last damaged locator. The next cold open
  // must resume after it and process the original as the seventeenth.
  const preceding = Array.from({length: 16}, (_, index) => index.toString(16).padStart(64, '0'));
  assert(preceding.every(key => key < history.key));
  database(db => {
    const remove = db.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ? AND revision = 0');
    for (const [id, key] of publishedKeys.entries()) {
      assert.equal(remove.run('public_index', key).changes, 1);
      assert.equal(remove.run('effect_result_payload_owner', fakeKey(5000 + id)).changes, 1);
    }
    const insert = db.prepare("INSERT INTO actql_records VALUES ('client_checkpoint_id_index', ?, 0, ?)");
    for (const key of preceding) insert.run(key, Buffer.from('unavailable fixture original'));
  });
  const blocked = await withReads();
  assert.deepEqual(blocked.locators, preceding);
  assert.deepEqual(observe(), before);
  database(db => {
    const cursor = db.prepare("SELECT body FROM actql_records WHERE namespace = 'native_expired_review_cursor'").get();
    assert(cursor?.body instanceof Uint8Array);
    assert.equal(Buffer.from(cursor.body).toString('utf8'), preceding.at(-1));
  });
  unlinkSync(join(installation, 'results', before.identity.allocation, 'test-owned-obstruction'));
  const sweep = await withReads();
  assert.deepEqual(sweep.locators, [history.key]);
  const after = observe();
  assertEffectInputRetired(before, after);
  database(db => {
    assert.equal(db.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'effect_result_payload_owner' AND revision = 1 AND body = ?")
      .get(Buffer.from('retired'))?.n, 1001);
    const remove = db.prepare("DELETE FROM actql_records WHERE namespace = 'client_checkpoint_id_index' AND record_key = ?");
    for (const key of preceding) assert.equal(remove.run(key).changes, 1);
  });
  const dbOpens = openedDatabases();
  assert.equal(dbOpens.legacy, 0);
  console.log(JSON.stringify({reads, blocked, sweep, position: 17, dbOpens}));
} finally {
  process.chdir(initialDirectory);
  registration.deregister();
  builtinSqlite.DatabaseSync = builtinDatabase;
  syncBuiltinESMExports();
}
