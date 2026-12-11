// Exercise a separately installed public Host against a retained root without
// changing its location or the identity of any owned file.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, unlinkSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join, resolve} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';
import {assertEffectInputRetired, observeEffectInput} from './observe-effect-input-retirement.mjs';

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
const before = observeEffectInput(installation, material);
assert.deepEqual(before.reservation, {bytes: 742, objects: 1});

type ScanCounts = {pages: number; keys: number; points: number; published: number; savedRuns: number};
type RetirementReads = Record<'cold' | 'close', ScanCounts>;
async function withReads(action: (phase: (value: 'close') => void) => Promise<void>) {
  let phase: 'cold' | 'close' = 'cold';
  const counts: RetirementReads = {
    cold: {pages: 0, keys: 0, points: 0, published: 0, savedRuns: 0},
    close: {pages: 0, keys: 0, points: 0, published: 0, savedRuns: 0},
  };
  const originalIterate = StatementSync.prototype.iterate;
  const originalGet = StatementSync.prototype.get;
  StatementSync.prototype.iterate = function(this: StatementSync, ...args: unknown[]) {
    const cursor = Reflect.apply(originalIterate, this, args) as ReturnType<StatementSync['iterate']>;
    if (this.sourceSQL.includes('INDEXED BY actql_effect_source_holding_pending')) {
      const read = counts[phase];
      read.pages++;
      const next = cursor.next.bind(cursor);
      cursor.next = () => {
        const row = next();
        if (!row.done) read.keys++;
        return row;
      };
    }
    return cursor;
  };
  StatementSync.prototype.get = function(this: StatementSync, ...args: unknown[]) {
    const operands = args[0] !== null && typeof args[0] === 'object' ? Object.values(args[0]) : args;
    if (/FROM main\.actql_records\b/u.test(this.sourceSQL) && /record_key\s*=\s*\?/u.test(this.sourceSQL)) {
      if (operands.includes('effect_source_custody')) counts[phase].points++;
      if (operands.includes('client_runs')) counts[phase].savedRuns++;
      if (operands.includes('public_index')) counts[phase].published++;
    }
    return Reflect.apply(originalGet, this, args);
  };
  try {await action(value => { phase = value; });}
  finally {
    StatementSync.prototype.iterate = originalIterate;
    StatementSync.prototype.get = originalGet;
  }
  return counts;
}

const initialDirectory = process.cwd();
try {
  process.chdir(handoff);
  assert.equal(before.state, 'reclaiming');
  const databaseFile = join(installation, 'state', 'client.sqlite3');
  const fakeKey = (id: number) => 'sha256:' + id.toString(16).padStart(64, '0');
  function seedHistory(start: number, end: number) {
    if (start === end) return;
    const db = new DatabaseSync(databaseFile);
    try {
      const template = db.prepare("SELECT body FROM actql_records WHERE namespace = 'effect_source_custody' AND record_key = ?")
        .get(material!)?.body;
      assert.ok(template instanceof Uint8Array);
      const custody = JSON.parse(Buffer.from(template).toString('utf8'));
      const insert = db.prepare("INSERT INTO actql_records VALUES ('effect_source_custody', ?, 1, ?)");
      db.exec('BEGIN IMMEDIATE');
      for (let id = start; id < end; id++) {
        const holding = fakeKey(1000 + id);
        insert.run(holding, Buffer.from(JSON.stringify({...custody, holding_cid: holding, cleanup_complete: true})));
      }
      db.exec('COMMIT');
    } finally {db.close();}
  }
  const reads: {completed: number; counts: RetirementReads}[] = [];
  let inserted = 0;
  for (const completed of [0, 100, 1000]) {
    seedHistory(inserted, completed);
    inserted = completed;
    const counts = await withReads(async closing => {
      const client = await open();
      closing('close');
      await client.close();
    });
    assert.equal(counts.cold.pages, 1);
    assert.equal(counts.close.pages, 1);
    assert.equal(counts.cold.keys, 1);
    assert.equal(counts.close.keys, 1);
    assert.ok(counts.cold.points > 0 && counts.close.points > 0);
    if (reads.length !== 0) assert.deepEqual(counts, reads[0]!.counts);
    reads.push({completed, counts});
    assert.deepEqual(observeEffectInput(installation, material), before);
  }

  // Publication selection needs the indexed pointer only. Give each fixture
  // holding a distinct, canonical Run Definition and a matching public pointer.
  // Omit saved Run bodies so any attempt to restore them is observable.
  const {ref} = JSON.parse(readFileSync('handoff.json', 'utf8')) as
    {ref: {namespaceId: string; authorityScopeCid: string}};
  const pending = (id: number) => 'sha256:' + 'f'.repeat(60) + id.toString(16).padStart(4, '0');
  const sha = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const publicKey = (definition: string) => sha({
    authority_scope_cid: ref.authorityScopeCid, namespace_id: ref.namespaceId,
    run_definition_cid: definition, version: 'actql-public-index-key/0.1',
  });
  const publishedKeys: string[] = [];
  const publishedReads: {published: number; counts: RetirementReads}[] = [];
  for (const count of [0, 100, 1000]) {
    if (publishedKeys.length < count) {
      const history = new DatabaseSync(databaseFile);
      try {
        const template = history.prepare("SELECT body FROM actql_records WHERE namespace = 'effect_source_custody' AND record_key = ?").get(material)?.body;
        assert.ok(template instanceof Uint8Array);
        const custody = JSON.parse(Buffer.from(template).toString('utf8'));
        const originalDefinition = JSON.parse(custody.run_definition);
        const {run_definition_cid: originalCid, ...definition} = originalDefinition;
        assert.equal(originalCid, 'sha256:' + sha(definition));
        const insert = history.prepare("INSERT INTO actql_records VALUES (?, ?, 0, ?)");
        history.exec('BEGIN IMMEDIATE');
        for (let index = publishedKeys.length; index < count; index++) {
          const holding = pending(index);
          assert.ok(material < holding);
          const named = {...definition, run_id: 'published-fixture-' + index};
          const cid = 'sha256:' + sha(named);
          const runDefinition = Object.fromEntries(Object.entries({...named, run_definition_cid: cid}).sort(([a], [b]) => a < b ? -1 : 1));
          insert.run('effect_source_custody', holding, Buffer.from(JSON.stringify({...custody, holding_cid: holding,
            run_definition: JSON.stringify(runDefinition)})));
          const key = publicKey(cid);
          insert.run('public_index', key, Buffer.from('sha256:' + '3'.repeat(64)));
          publishedKeys.push(key);
        }
        history.exec('COMMIT');
      } finally {history.close();}
    }
    const counts = await withReads(async closing => {
      const client = await open();
      closing('close');
      await client.close();
    });
    assert.equal(counts.cold.pages, 1);
    assert.equal(counts.close.pages, count === 0 ? 1 : 2);
    assert.equal(counts.cold.keys, count === 0 ? 1 : 16);
    assert.equal(counts.close.keys, count === 0 ? 1 : 32);
    const baseline = publishedReads[0]?.counts ?? counts;
    assert.equal(counts.cold.savedRuns, baseline.cold.savedRuns);
    assert.equal(counts.close.savedRuns, baseline.close.savedRuns);
    if (count !== 0) {
      assert.equal(counts.cold.published - baseline.cold.published, 15);
      assert.equal(counts.close.published - baseline.close.published, 31);
    }
    publishedReads.push({published: count, counts});
    assert.deepEqual(observeEffectInput(installation, material), before);
  }
  const cleanup = new DatabaseSync(databaseFile);
  try {
    const remove = cleanup.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ?');
    cleanup.exec('BEGIN IMMEDIATE');
    for (const [id, key] of publishedKeys.entries()) {
      remove.run('public_index', key);
      remove.run('effect_source_custody', pending(id));
    }
    cleanup.exec('COMMIT');
  } finally {cleanup.close();}

  // A blocked page must not keep the valid original at position 17 from
  // being processed during an immediate shutdown.
  const db = new DatabaseSync(databaseFile);
  try {
    const preceding = Array.from({length: 16}, (_, index) => fakeKey(index));
    assert.ok(preceding.every(key => key < material!));
    const insert = db.prepare("INSERT INTO actql_records VALUES ('effect_source_custody', ?, 0, ?)");
    for (const key of preceding) insert.run(key, Buffer.from('unavailable fixture original'));
    assert.equal(db.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'effect_source_custody' AND revision = 0 AND record_key < ?")
      .get(material!)?.n, 16);
  } finally {db.close();}
  unlinkSync(join(installation, 'results', before.allocation, 'test-owned-obstruction'));
  const sweep = await withReads(async closing => {
    const client = await open();
    closing('close');
    await client.close();
  });
  assert.equal(sweep.cold.keys, 16);
  assert.equal(sweep.close.pages, 2);
  assert.equal(sweep.close.keys, 17);
  const after = observeEffectInput(installation, material);
  assertEffectInputRetired(before, after);
  const done = new DatabaseSync(databaseFile, {readOnly: true});
  try {
    assert.equal(done.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'effect_source_custody' AND revision = 1")
      .get()?.n, 1001);
  } finally {done.close();}
  const dbOpens = openedDatabases();
  assert.equal(dbOpens.legacy, 0);
  console.log(JSON.stringify({reads, publishedReads, sweep, position: 17, before, after, dbOpens}));
} finally {
  process.chdir(initialDirectory);
  registration.deregister();
  builtinSqlite.DatabaseSync = builtinDatabase;
  syncBuiltinESMExports();
}
