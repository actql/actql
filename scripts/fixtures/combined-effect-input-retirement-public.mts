// Exercise a separately installed public Host against a retained root without
// changing its location or the identity of any owned file.
import assert from 'node:assert/strict';
import {readFileSync, unlinkSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join, resolve} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';
import {assertEffectInputRetired, observeEffectInput} from './observe-effect-input-retirement.mjs';

type PublicClient = {
  attach(ref: unknown): Promise<{status(): Promise<{run_id: string; status: string}>}>;
  close(): Promise<void>;
};
type Recorder = {
  DatabaseSync: typeof DatabaseSync;
  registerSqliteOpenRecorder(): {deregister(): void};
  observeCombinedRunJournal(root: string): () => {combined: number; legacy: number};
};

const [consumerPath, handoffPath, material, mode = 'retained'] = process.argv.slice(2);
assert.ok(consumerPath && handoffPath && /^sha256:[0-9a-f]{64}$/u.test(material ?? ''));
assert.ok(mode === 'retained' || mode === 'scan-and-drain');
const handoff = resolve(handoffPath);
const installation = join(handoff, '.actql');
const recorder = await import(new URL(mode === 'scan-and-drain' ? './sqlite-open-record.fixture.mjs' :
  '../../adapters/host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url).href) as Recorder;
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

type ScanCounts = {pages: number; keys: number; points: number};
type RetirementReads = Record<'cold' | 'close', ScanCounts>;
async function withReads(action: (phase: (value: 'close') => void) => Promise<void>) {
  let phase: 'cold' | 'close' = 'cold';
  const counts: RetirementReads = {
    cold: {pages: 0, keys: 0, points: 0},
    close: {pages: 0, keys: 0, points: 0},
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
    if (operands.includes('effect_source_custody') && /FROM main\.actql_records\b/u.test(this.sourceSQL) &&
        /record_key\s*=\s*\?/u.test(this.sourceSQL)) counts[phase].points++;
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
  if (mode === 'retained') {
    const original = JSON.parse(readFileSync('handoff.json', 'utf8')) as {ref: unknown; runId: string};
    const counts = await withReads(async closing => {
      const client = await open();
      try {
        const status = await (await client.attach(original.ref)).status();
        assert.equal(status.run_id, original.runId);
        assert.equal(status.status, 'failed');
        assertEffectInputRetired(before, observeEffectInput(installation, material));
      } finally {closing('close'); await client.close();}
    });
    const after = observeEffectInput(installation, material);
    assertEffectInputRetired(before, after);
    const dbOpens = openedDatabases();
    assert.equal(dbOpens.legacy, 0);
    assert.ok(dbOpens.combined > 0);
    console.log(JSON.stringify({before, after, counts, dbOpens}));
  } else {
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
    console.log(JSON.stringify({reads, sweep, position: 17, before, after, dbOpens}));
  }
} finally {
  process.chdir(initialDirectory);
  registration.deregister();
  builtinSqlite.DatabaseSync = builtinDatabase;
  syncBuiltinESMExports();
}
