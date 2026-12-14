import test, {type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, type SQLInputValue, type StatementSync} from 'node:sqlite';
import {openDeliveryAttemptIndex} from './delivery-attempt-index.mjs';

type Index = Awaited<ReturnType<typeof openDeliveryAttemptIndex>>;
type OutcomeError = Error & {outcome: 'unknown'; code?: string};
type StatementRead = {args: SQLInputValue[]; rows: {semantic_cid: string}[]};
type StatementWrite = {args: SQLInputValue[]; changes: number};

function publicationBlockWork(t: TestContext) {
  let armed = false;
  const reads: StatementRead[] = [], writes: StatementWrite[] = [];
  let commits = 0;
  const prepare = DatabaseSync.prototype.prepare, exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = Reflect.apply(prepare, this, [sql]);
    for (const method of ['get', 'all', 'run'] as const) {
      const original = statement[method];
      t.mock.method(statement, method, function(this: StatementSync, ...args: SQLInputValue[]) {
        const result = Reflect.apply(original, this, args);
        if (armed && /^SELECT \* FROM publication_contracts WHERE semantic_cid(?:=| IN )/u.test(sql)) {
          reads.push({args, rows: method === 'all' ? result : result === undefined ? [] : [result]});
        }
        if (armed && /^INSERT INTO publication_contracts /u.test(sql)) writes.push({args, changes: result.changes});
        return result;
      });
    }
    return statement;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = Reflect.apply(exec, this, [sql]);
    if (armed && sql === 'COMMIT') commits++;
    return result;
  });
  return {arm() {armed = true;}, disarm() {armed = false;},
    snapshot() {return {reads, writes, commits};}};
}

test('publication quota selection bounds exact keys across blocks and refuses invalid input before reading', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-quota-selection-'));
  let index!: Index;
  const work = publicationBlockWork(t);
  t.after(async () => {work.disarm(); index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, maxEntries: 96, maxWireBytes: 4096});
  index.migrate([]);
  const entry = (n: number) => ({semantic_cid: 'sha256:' + n.toString(16).padStart(64, '0'),
    name: 'invocation', wire: '{}', byte_count: 2});
  const selected = Array.from({length: 65}, (_, n) => entry(n + 1));
  const unrelated = Array.from({length: 8}, (_, n) => entry(n + 100));
  const installed = [...selected.slice(0, 63), ...unrelated];
  index.putPublicationContracts(installed, {objects: installed.length, bytes: installed.length * 2});
  const before = index.publicationUsage();
  work.arm();
  const rows = index.publicationContracts(selected.map(row => row.semantic_cid));
  work.disarm();
  assert.equal(rows.length, 63);
  assert(Object.isFrozen(rows) && rows.every(Object.isFrozen));
  assert.deepEqual(new Set(rows.map(row => row.semantic_cid)), new Set(selected.slice(0, 63).map(row => row.semantic_cid)));
  assert.deepEqual(work.snapshot().reads.map(read => read.args.length), [64, 1]);
  assert.equal(work.snapshot().reads.flatMap(read => read.rows).length, 63);
  assert.equal(work.snapshot().commits, 0);
  assert.deepEqual(index.publicationUsage(), before);
  assert.deepEqual(index.publicationContracts([selected[0].semantic_cid, selected[0].semantic_cid]), [selected[0]]);
  assert.deepEqual(index.publicationContracts([]), []);
  const readCount = work.snapshot().reads.length;
  work.arm();
  for (const invalid of [null, [undefined], Array(1), ['foreign'], Array(97).fill(selected[0].semantic_cid)]) {
    assert.throws(() => index.publicationContracts(invalid as Parameters<Index['publicationContracts']>[0]), {code: 'InvalidDeliveryAttemptIndex'});
  }
  work.disarm();
  assert.equal(work.snapshot().reads.length, readCount);
  index.close();
  assert.throws(() => index.publicationContracts([]), {code: 'DeliveryAttemptIndexClosed'});
});

test('publication mutation consumes only its original unchanged preflight once', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-preflight-once-'));
  let index!: Index;
  const work = publicationBlockWork(t);
  t.after(async () => {work.disarm(); index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, initializeEmpty: true, maxEntries: 4, maxWireBytes: 4096});
  const entries = ['1', '2'].map(value => ({semantic_cid: 'sha256:' + value.repeat(64),
    name: 'invocation', wire: '{}', byte_count: 2}));
  work.arm();
  const selected = index.publicationContracts(entries.map(entry => entry.semantic_cid));
  index.putPublicationContracts(entries, {objects: 2, bytes: 4}, undefined, selected);
  assert.equal(work.snapshot().reads.length, 1);
  assert.equal(work.snapshot().commits, 1);
  const next = index.publicationContracts(entries.map(entry => entry.semantic_cid));
  assert(Object.isFrozen(next) && next.every(Object.isFrozen));
  assert.throws(() => {next[0].wire = 'changed';}, TypeError);
  index.putPublicationContracts(entries, {objects: 0, bytes: 0}, undefined, next);
  assert.equal(work.snapshot().reads.length, 2, 'a new operation observes its own rows');
  index.putPublicationContracts(entries, {objects: 0, bytes: 0}, undefined, next);
  assert.equal(work.snapshot().reads.length, 3, 'even unchanged no-op selection is spent once');
  assert.equal(work.snapshot().commits, 1, 'unchanged bodies do not manufacture another durable mutation');
});

test('publication preflight copies foreign keys and actual mutation keep full selection', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-preflight-boundaries-'));
  let index!: Index, foreign!: Index;
  const work = publicationBlockWork(t);
  t.after(async () => {work.disarm(); index?.close(); foreign?.close(); await rm(directory, {recursive: true});});
  const options = {create: true, initializeEmpty: true, maxEntries: 4, maxWireBytes: 4096};
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'), options);
  foreign = await openDeliveryAttemptIndex(join(directory, 'foreign.sqlite3'), options);
  const entry = {semantic_cid: 'sha256:' + '1'.repeat(64), name: 'invocation', wire: '{}', byte_count: 2};
  const other = {...entry, semantic_cid: 'sha256:' + '2'.repeat(64)};
  index.putPublicationContracts([entry], {objects: 1, bytes: 2});
  for (const copied of [Object.freeze([]), [...index.publicationContracts([entry.semantic_cid])],
    foreign.publicationContracts([entry.semantic_cid])]) {
    work.arm(); const before = work.snapshot().reads.length;
    index.putPublicationContracts([entry], {objects: 0, bytes: 0}, undefined, copied);
    assert.equal(work.snapshot().reads.length, before + 1);
    work.disarm();
  }
  const wrongKeys = index.publicationContracts([entry.semantic_cid]);
  work.arm(); let before = work.snapshot().reads.length;
  index.putPublicationContracts([other], {objects: 1, bytes: 2}, undefined, wrongKeys);
  assert.equal(work.snapshot().reads.length, before + 1);
  work.disarm();
  const original = index.publicationContracts([entry.semantic_cid]);
  index.removePublicationContract(entry);
  const changed = {...entry, wire: '{"changed":1}', byte_count: 13};
  index.putPublicationContracts([changed], {objects: 1, bytes: 13});
  work.arm(); before = work.snapshot().reads.length;
  assert.throws(() => index.putPublicationContracts([entry], {objects: 0, bytes: 0}, undefined, original),
    {code: 'PublicationSemanticIdentityConflict'});
  assert.equal(work.snapshot().reads.length, before + 1, 'actual native mutation invalidates the old observation');
  work.disarm(); index.close();
  assert.throws(() => index.putPublicationContracts([entry], {objects: 0, bytes: 0}, undefined, original),
    {code: 'DeliveryAttemptIndexClosed'});
});

for (const afterCommit of [false, true]) {
test(`publication preflight ${afterCommit ? 'committed' : 'rolled-back'} Unknown reacquires before original confirmation`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-preflight-unknown-'));
  let index!: Index, armed = false, lost = false;
  const work = publicationBlockWork(t), exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && !lost && sql === 'COMMIT') {
      lost = true; if (afterCommit) Reflect.apply(exec, this, [sql]);
      throw Object.assign(new Error('lost original preflight mutation reply'), {code: 'EIO'});
    }
    return Reflect.apply(exec, this, [sql]);
  });
  t.after(async () => {armed = false; work.disarm(); index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, initializeEmpty: true, maxEntries: 4, maxWireBytes: 4096});
  const entry = {semantic_cid: 'sha256:' + '1'.repeat(64), name: 'invocation', wire: '{}', byte_count: 2};
  work.arm();
  const selected = index.publicationContracts([entry.semantic_cid]);
  armed = true;
  assert.throws(() => index.putPublicationContracts([entry], {objects: 1, bytes: 2}, undefined, selected),
    error => (error as OutcomeError).outcome === 'unknown');
  assert(lost);
  assert.equal(work.snapshot().reads.length, 1);
  assert.throws(() => index.publicationContracts([entry.semantic_cid]), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  index.putPublicationContracts([entry], {objects: 1, bytes: 2}, undefined, selected);
  assert.equal(work.snapshot().reads.length, 2, 'same-original retry selects actual current rows, not the spent observation');
  assert.deepEqual(index.publicationContract(entry.semantic_cid), entry);
  assert.equal(index.publicationUsage().objects, 1);
  assert.equal(index.publicationUsage().bytes, 2);
  assert.equal(work.snapshot().commits, afterCommit ? 2 : 1, 'only real successful COMMIT calls are counted');
});
}

test('native publication block selects only supplied keys and groups its insertion calls', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-block-'));
  let index!: Index;
  const work = publicationBlockWork(t);
  t.after(async () => {work.disarm(); index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, maxEntries: 128, maxWireBytes: 4096});
  index.migrate([]);
  const entry = (n: number) => ({semantic_cid: 'sha256:' + n.toString(16).padStart(64, '0'),
    name: 'invocation', wire: '{}', byte_count: 2});
  const selected = Array.from({length: 8}, (_, n) => entry(n + 1));
  const unrelated = Array.from({length: 24}, (_, n) => entry(n + 100));
  const installed = [...selected.slice(0, 2), ...unrelated];
  index.putPublicationContracts(installed, {objects: installed.length, bytes: installed.length * 2});
  const before = index.publicationUsage();
  work.arm();
  index.putPublicationContracts(selected, {objects: 6, bytes: 12});
  work.disarm();
  for (const row of [...selected, ...unrelated]) assert.deepEqual(index.publicationContract(row.semantic_cid), row);
  const usage = index.publicationUsage();
  assert.equal(usage.objects, before.objects + 6);
  assert.equal(usage.bytes, before.bytes + 12);
  const observed = work.snapshot(), keys = new Set(selected.map(row => row.semantic_cid));
  assert.deepEqual(observed.reads.flatMap(read => read.args).filter(value => value !== null).sort(), [...keys].sort());
  assert.equal(observed.reads.flatMap(read => read.rows).length, 2);
  assert(observed.reads.every(read => read.rows.every(row => keys.has(row.semantic_cid))), 'unrelated rows are not acquired');
  assert.equal(observed.writes.reduce((sum, write) => sum + write.changes, 0), 6);
  assert.deepEqual({selectedStatements: observed.reads.length, insertStatements: observed.writes.length,
    commits: observed.commits}, {selectedStatements: 1, insertStatements: 1, commits: 1});
});

test('native publication block preserves total bounds across multiple native handoffs', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-block-bound-'));
  let index!: Index;
  const work = publicationBlockWork(t);
  t.after(async () => {work.disarm(); index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, maxEntries: 66, maxWireBytes: 4096});
  index.migrate([]);
  const rows = Array.from({length: 65}, (_, n) => ({semantic_cid: 'sha256:' + (n + 1).toString(16).padStart(64, '0'),
    name: 'invocation', wire: '{}', byte_count: 2}));
  work.arm();
  index.putPublicationContracts(rows, {objects: 65, bytes: 130});
  work.disarm();
  const actual = work.snapshot();
  assert.deepEqual({reads: actual.reads.length, writes: actual.writes.length, commits: actual.commits},
    {reads: 2, writes: 2, commits: 1});
  assert.equal(actual.writes.reduce((sum, write) => sum + write.changes, 0), 65);
  assert.deepEqual(actual.reads.flatMap(read => read.args), rows.map(row => row.semantic_cid));
  const before = index.publicationUsage();
  assert.throws(() => index.putPublicationContracts([rows[0], rows[0]], {objects: 0, bytes: 0}),
    {code: 'InvalidDeliveryAttemptIndex'});
  assert.throws(() => index.putPublicationContracts([{...rows[0], wire: '[]'}], {objects: 0, bytes: 0}),
    {code: 'PublicationSemanticIdentityConflict'});
  const extra = {...rows[0], semantic_cid: 'sha256:' + 'f'.repeat(64)};
  assert.throws(() => index.putPublicationContracts([extra], {objects: 0, bytes: 0}),
    {code: 'PublicationStoreCapacity'});
  assert.throws(() => index.putPublicationContracts([...rows, extra, {...extra, semantic_cid: 'sha256:' + 'e'.repeat(64)}],
    {objects: 2, bytes: 4}), {code: 'DeliveryAttemptIndexLimit'});
  assert.deepEqual(index.publicationUsage(), before);
  for (const row of rows) assert.deepEqual(index.publicationContract(row.semantic_cid), row);
});

for (const afterCommit of [false, true]) {
test(`native publication block retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-publication-block-unknown-'));
  let index!: Index, armed = false, lost = false, commits = 0;
  t.after(async () => {armed = false; index?.close(); await rm(directory, {recursive: true});});
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') {
      commits++;
      if (!lost) {
        lost = true;
        if (afterCommit) Reflect.apply(exec, this, [sql]);
        throw Object.assign(new Error('publication block COMMIT reply lost'), {code: 'EIO'});
      }
    }
    return Reflect.apply(exec, this, [sql]);
  });
  const path = join(directory, 'index.sqlite3'), options = {create: false, maxEntries: 66, maxWireBytes: 4096};
  index = await openDeliveryAttemptIndex(path, {...options, create: true}); index.migrate([]);
  const rows = Array.from({length: 65}, (_, n) => ({semantic_cid: 'sha256:' + (n + 1).toString(16).padStart(64, '0'),
    name: 'invocation', wire: '{}', byte_count: 2}));
  const put = () => index.putPublicationContracts(rows, {objects: 65, bytes: 130});
  armed = true;
  assert.throws(put, error => (error as OutcomeError).outcome === 'unknown');
  assert.equal(lost, true);
  assert.throws(() => index.publicationUsage(), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => index.putPublicationContracts([...rows].reverse(), {objects: 65, bytes: 130}),
    {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => index.putPublicationContracts([{...rows[0], wire: '[]'}], {objects: 65, bytes: 130}),
    {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  put();
  assert.equal(commits, 2, 'same original retry confirms through a real new COMMIT');
  armed = false;
  assert.equal(index.publicationUsage().objects, 65);
  assert.equal(index.publicationUsage().bytes, 130);
  for (const row of rows) assert.deepEqual(index.publicationContract(row.semantic_cid), row);
  index.close(); index = await openDeliveryAttemptIndex(path, options);
  assert.equal(index.publicationUsage().objects, 65);
  for (const row of rows) assert.deepEqual(index.publicationContract(row.semantic_cid), row);
});
}

test('Result cleanup lifecycle is durable and native close alone never seals it', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-result-recovery-'));
  let index!: Index, armed = false, commits = 0;
  t.after(async () => {armed = false; index?.close(); await rm(directory, {recursive: true});});
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') commits++;
    return Reflect.apply(exec, this, [sql]);
  });
  const path = join(directory, 'index.sqlite3'), options = {create: false, maxEntries: 4, maxWireBytes: 4096};
  index = await openDeliveryAttemptIndex(path, {...options, create: true}); index.migrate([]);
  assert.equal(index.resultDeletionRecoveryRequired(), false);
  armed = true;
  index.beginResultDeletionLifetime(); index.beginResultDeletionLifetime();
  assert.equal(commits, 1, 'one real intent commit for this cleanup lifetime');
  assert.equal(index.resultDeletionRecoveryRequired(), true);
  index.close(); assert.equal(commits, 1, 'database close is not a Result cleanup acknowledgement');
  armed = false; index = await openDeliveryAttemptIndex(path, options);
  assert.equal(index.resultDeletionRecoveryRequired(), true);
  armed = true;
  index.retainResultDeletionSeal(); index.retainResultDeletionSeal();
  assert.equal(commits, 1, 'retaining the Store acknowledgement is not a native seal ACK');
  index.close();
  assert.equal(commits, 2, 'one real seal after the Store reports its original children settled');
  armed = false;
  index = await openDeliveryAttemptIndex(path, options);
  assert.equal(index.resultDeletionRecoveryRequired(), false);
});

test('Result cleanup lifecycle refuses adopted row loss', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-result-recovery-loss-'));
  t.after(() => rm(directory, {recursive: true}));
  const path = join(directory, 'index.sqlite3'), options = {create: false, maxEntries: 4, maxWireBytes: 4096};
  const index = await openDeliveryAttemptIndex(path, {...options, create: true}); index.migrate([]); index.close();
  const database = new DatabaseSync(path);
  try {database.exec('DELETE FROM result_deletion_recovery');}
  finally {database.close();}
  await assert.rejects(openDeliveryAttemptIndex(path, options), {code: 'DeliveryAttemptIndexUnavailable'});
});

for (const phase of ['begin', 'seal']) for (const afterCommit of [false, true]) {
test(`Result cleanup lifecycle ${phase} retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-result-recovery-unknown-'));
  let index!: Index, armed = false, lost = false;
  t.after(async () => {armed = false; index?.close(); await rm(directory, {recursive: true});});
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && !lost && sql === 'COMMIT') {
      lost = true;
      if (afterCommit) Reflect.apply(exec, this, [sql]);
      throw Object.assign(new Error('lost Result cleanup lifecycle reply'), {code: 'EIO'});
    }
    return Reflect.apply(exec, this, [sql]);
  });
  const path = join(directory, 'index.sqlite3'), options = {create: false, maxEntries: 4, maxWireBytes: 4096};
  index = await openDeliveryAttemptIndex(path, {...options, create: true}); index.migrate([]);
  if (phase === 'seal') {index.beginResultDeletionLifetime(); index.retainResultDeletionSeal();}
  const change = () => index[phase === 'begin' ? 'beginResultDeletionLifetime' : 'close']();
  armed = true;
  assert.throws(change, error => (error as OutcomeError).outcome === 'unknown');
  const refusal = phase === 'begin' ? 'DeliveryAttemptIndexCommitOutcomeUnknown' : 'DeliveryAttemptIndexCleanupPending';
  assert.throws(() => index.publicationUsage(), {code: refusal});
  assert.throws(() => index.putPublicationContracts([], {objects: 0, bytes: 0}), {code: refusal});
  change();
  if (phase === 'begin') assert.equal(index.resultDeletionRecoveryRequired(), true);
  index.close(); armed = false;
  index = await openDeliveryAttemptIndex(path, options);
  assert.equal(index.resultDeletionRecoveryRequired(), phase === 'begin');
});
}

for (const afterCommit of [false, true]) {
test(`Result cleanup keeps recovery dirty when an unrelated ${afterCommit ? 'committed' : 'rolled-back'} Unknown closes`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-result-recovery-unrelated-'));
  let index!: Index, armed = false, lost = false, commits = 0;
  t.after(async () => {armed = false; index?.close(); await rm(directory, {recursive: true});});
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') {
      commits++;
      if (!lost) {
        lost = true; if (afterCommit) Reflect.apply(exec, this, [sql]);
        throw Object.assign(new Error('unrelated original native reply lost'), {code: 'EIO'});
      }
    }
    return Reflect.apply(exec, this, [sql]);
  });
  const path = join(directory, 'index.sqlite3'), options = {create: false, maxEntries: 4, maxWireBytes: 4096};
  index = await openDeliveryAttemptIndex(path, {...options, create: true}); index.migrate([]);
  index.beginResultDeletionLifetime();
  armed = true;
  const body = {semantic_cid: 'sha256:' + 'a'.repeat(64), name: 'invocation', wire: '{}', byte_count: 2};
  let primary!: OutcomeError;
  assert.throws(() => index.putPublicationContracts([body], {objects: 1, bytes: 2}),
    error => {primary = error as OutcomeError; return (error as OutcomeError).outcome === 'unknown';});
  index.retainResultDeletionSeal();
  index.close();
  assert.equal(commits, 1, 'native close does not invent a confirmation for the unrelated mutation or seal');
  assert.equal(primary.outcome, 'unknown');
  armed = false; index = await openDeliveryAttemptIndex(path, options);
  assert.equal(index.resultDeletionRecoveryRequired(), true);
});
}

test('metadata deletion transfer and native inventory retirement share the original transaction',async t=>{
  const directory=await mkdtemp(join(tmpdir(),'actql-metadata-fence-transfer-'));
  let index!: Index,armed=false,commits=0;t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if(armed&&sql==='COMMIT')commits++;return Reflect.apply(exec,this,[sql]);
  });
  index=await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),{create:true,maxEntries:1,maxWireBytes:4096});
  index.migrate([]);index.migratePublicationRecovery([]);index.migrateMetadataDeletionFences([],true);
  const original={public_index_cid:'sha256:'+'1'.repeat(64),inventory_wire:'{"same":1}'};
  const fence={metadata_key:'2'.repeat(64),run_cid:'sha256:'+'3'.repeat(64)};
  index.stageNativePublicationInventory(original);armed=true;
  index.retireNativePublicationInventory(original,fence);
  assert.equal(commits,1);assert.deepEqual(index.pendingPublications(),[]);
  assert.equal(index.nativePublicationInventory(original.public_index_cid),undefined);
  assert.deepEqual(index.metadataDeletionFence(fence.metadata_key),{...fence,retired:0});
  index.retireNativePublicationInventory(original,fence);assert.equal(commits,1);
});

for(const finish of [false,true])for(const afterCommit of [false,true]) {
test(`metadata deletion fence ${finish?'completion':'transfer'} retains ${afterCommit?'committed':'rolled-back'} Unknown`,async t=>{
  const directory=await mkdtemp(join(tmpdir(),'actql-metadata-fence-unknown-'));
  let index!: Index,armed=false,lost=false;t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if(armed&&!lost&&sql==='COMMIT'){
      lost=true;if(afterCommit)Reflect.apply(exec,this,[sql]);
      throw Object.assign(new Error('lost original metadata fence reply'),{code:'EIO'});
    }
    return Reflect.apply(exec,this,[sql]);
  });
  index=await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),{create:true,maxEntries:2,maxWireBytes:4096});
  index.migrate([]);index.migratePublicationRecovery([]);index.migrateMetadataDeletionFences([],true);
  const fence={metadata_key:'1'.repeat(64),run_cid:'sha256:'+'2'.repeat(64)};
  if(finish)index.retireNativePublicationInventory(undefined,fence);
  const mutate=(value: Parameters<Index['finishMetadataDeletionFence']>[0])=>finish?index.finishMetadataDeletionFence(value):index.retireNativePublicationInventory(undefined,value);
  armed=true;assert.throws(()=>mutate(fence),error=>(error as OutcomeError).outcome==='unknown');
  assert.throws(()=>index.hasRunMetadataDeletionFence(fence.run_cid),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(()=>mutate({...fence,run_cid:'sha256:'+'3'.repeat(64)}),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  mutate(fence);
  assert.deepEqual(index.metadataDeletionFence(fence.metadata_key),{...fence,retired:finish?1:0});
});
}

function referenceInventory(owner: string, contract: string, holding: string) {
  const cid = (value: string) => 'sha256:' + value.repeat(64);
  return {public_index_cid: cid(owner), inventory_wire: JSON.stringify({
    contract_objects: [{semantic_cid: cid(contract)}], physical_holding_cids: [cid(holding)],
  })};
}

test('native reference selection binds kind CID and excluded owner without unrelated inventory reads', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-native-reference-selection-'));
  let index!: Index, armed = false, commits = 0, fullReads = 0;
  const reads: {args: SQLInputValue[]; rows: unknown[]}[] = [], exec = DatabaseSync.prototype.exec, prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = Reflect.apply(exec, this, [sql]);
    if (armed && sql === 'COMMIT') commits++;
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = Reflect.apply(prepare, this, [sql]), all = statement.all;
    t.mock.method(statement, 'all', function(this: StatementSync, ...args: SQLInputValue[]) {
      const rows = Reflect.apply(all, this, args);
      if (armed && sql.includes('FROM native_publication_references r')) reads.push({args, rows});
      if (armed && /^SELECT \* FROM native_publication_inventories ORDER BY/u.test(sql)) fullReads += rows.length;
      return rows;
    });
    return statement;
  });
  t.after(async () => {armed = false; index?.close(); await rm(directory, {recursive: true});});
  index = await openDeliveryAttemptIndex(join(directory, 'index.sqlite3'),
    {create: true, initializeEmpty: true, maxEntries: 4, maxWireBytes: 4096});
  const first = referenceInventory('1', 'a', 'b'), second = referenceInventory('2', 'a', 'b');
  const unrelated = referenceInventory('3', 'b', 'c');
  armed = true;
  for (const original of [first, second, unrelated]) index.stageNativePublicationInventory(original);
  assert.equal(commits, 3, 'body, pending and references share each original transaction');
  const holding = 'sha256:' + 'b'.repeat(64), contract = 'sha256:' + 'a'.repeat(64);
  assert.deepEqual(index.nativePublicationReferenceOwners('holding', holding, first.public_index_cid), [second]);
  assert.deepEqual(index.nativePublicationReferenceOwners('contract', contract), [first, second]);
  assert.deepEqual(index.nativePublicationReferenceOwners('contract', holding), [unrelated]);
  assert.equal(fullReads, 0);
  assert.deepEqual(reads.map(read => read.rows.length), [1, 2, 1]);
  const count = reads.length;
  for (const args of [['foreign', holding], ['holding', 'foreign'], ['holding', holding, null]]) {
    assert.throws(() => index.nativePublicationReferenceOwners(...args as Parameters<Index['nativePublicationReferenceOwners']>), {code: 'InvalidDeliveryAttemptIndex'});
  }
  assert.equal(reads.length, count, 'invalid selection performs no owner lookup');
  assert.equal(commits, 3, 'selection does not persist another representation');
  index.retireNativePublicationInventory(first);
  assert.equal(commits, 4, 'owner removal and reference removal share one transaction');
  assert.deepEqual(index.nativePublicationReferenceOwners('holding', holding), [second]);
  assert.deepEqual(index.pendingPublications(), [second, unrelated]);
  assert(Object.isFrozen(index.nativePublicationReferenceOwners('holding', holding)));
});

function nativeIndexOriginal(label = '1') {
  const digits = (value: string) => value.length === 64 ? value : value.repeat(64);
  const cid = (value: string) => 'sha256:' + digits(value);
  const key = {metadata_key:digits(label),namespace_id:'original namespace',
    authority_scope_cid:cid('a'),run_cid:cid(label)};
  const wire = JSON.stringify({index:label});
  const body = {semantic_cid:cid(label),name:'public_index_entry',wire,byte_count:Buffer.byteLength(wire)};
  const inventory = {public_index_cid:body.semantic_cid,inventory_wire:JSON.stringify({
    contract_objects:[{semantic_cid:body.semantic_cid}],physical_holding_cids:[],
  })};
  const bindings = [{result_definition_cid:cid('b'),binding_cid:cid('c'),material_cid:cid('d')}];
  const allowance = {objects:1,bytes:body.byte_count};
  const progress = {attemptCid:'sha256:e'+digits(label).slice(1),recordCid:'sha256:9'+digits(label).slice(1)};
  return {key,body,inventory,bindings,allowance,progress};
}

function prepareNativeIndexOriginal(index: Index, original: ReturnType<typeof nativeIndexOriginal>) {
  const first = 'sha256:f'+original.key.metadata_key.slice(1);
  index.putPublicationContracts([
    {semantic_cid:original.progress.attemptCid,name:'publication_attempt',wire:'{}',byte_count:2},
    {semantic_cid:first,name:'publication_record',wire:'{}',byte_count:2},
    {semantic_cid:original.progress.recordCid,name:'publication_record',wire:'{}',byte_count:2},
  ],{objects:3,bytes:6},{kind:'initial-attempt',attemptCid:original.progress.attemptCid,runCid:original.key.run_cid,
    records:[{sequence:0,recordCid:first,previousCid:null},{sequence:1,recordCid:original.progress.recordCid,previousCid:first}]});
}

const commitNativeIndexOriginal = (index: Index, original: ReturnType<typeof nativeIndexOriginal>) => index.commitNativePublicationIndex(
  original.key,original.body,original.inventory,original.bindings,original.allowance,original.progress);

test('native Index commits its complete key body inventory and payload owners atomically', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-native-index-atomic-'));
  let index!: Index, armed = false, commits = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = Reflect.apply(exec,this,[sql]); if (armed && sql === 'COMMIT') commits++; return result;
  });
  t.after(async () => {armed = false; index?.close(); await rm(directory,{recursive:true});});
  const path = join(directory,'index.sqlite3'),options = {create:false,maxEntries:8,maxWireBytes:4096};
  index = await openDeliveryAttemptIndex(path,{...options,create:true,initializeEmpty:true});
  const original = nativeIndexOriginal();
  prepareNativeIndexOriginal(index,original);
  const before = index.publicationUsage();
  armed = true;
  assert.equal(commitNativeIndexOriginal(index,original).created,true);
  assert.equal(commits,1);
  const selected = index.nativePublicationIndex(original.key.metadata_key);
  assert.deepEqual(selected,{...original.key,body:original.body,ack_revision:1});
  assert(Object.isFrozen(selected) && Object.isFrozen(selected.body));
  assert.deepEqual(index.nativePublicationInventory(original.body.semantic_cid),original.inventory);
  assert.deepEqual(index.pendingPublications(),[original.inventory]);
  assert.deepEqual(index.nativePublicationReferenceOwners('contract',original.body.semantic_cid),[original.inventory]);
  assert.deepEqual(index.nativePublicationMaterialReferences(original.bindings[0].material_cid),[
    {...original.bindings[0],public_index_cid:original.body.semantic_cid,metadata_key:original.key.metadata_key},
  ]);
  assert.equal(commitNativeIndexOriginal(index,original).created,false);
  assert.equal(commits,1,'an already acknowledged original is not a new mutation');
  assert.throws(() => commitNativeIndexOriginal(index,{...nativeIndexOriginal('2'),key:original.key}),
    {code:'PublicationCommitConflict'});
  assert.throws(() => commitNativeIndexOriginal(index,{...original,key:{...original.key,namespace_id:'foreign'}}),
    {code:'PublicationCommitConflict'});
  assert.equal(index.publicationUsage().objects,before.objects+1);
  assert.equal(index.publicationUsage().bytes,before.bytes+original.body.byte_count);
  armed = false; index.close();
  index = await openDeliveryAttemptIndex(path,options);
  assert.deepEqual(index.nativePublicationIndex(original.key.metadata_key),selected);
  armed = true;
  const confirmed = index.confirmNativePublicationIndex(selected!);
  assert.equal(confirmed.ack_revision,2);
  assert.equal(commits,2,'independent durable confirmation is one real same-original write');
  index.retireNativePublicationInventory(original.inventory,{metadata_key:original.key.metadata_key,run_cid:original.key.run_cid});
  assert.equal(index.nativePublicationIndex(original.key.metadata_key),undefined);
  assert.deepEqual(index.nativePublicationMaterialReferences(original.bindings[0].material_cid),[]);
  assert.deepEqual(index.publicationContract(original.body.semantic_cid),original.body,'physical metadata reclamation remains separate');
  assert.throws(() => commitNativeIndexOriginal(index,original),{code:'PublicationMetadataDeleted'});
  index.removePublicationContract(original.body);
  assert.equal(index.publicationUsage().objects,before.objects);
});

test('native Index quota and duplicate binding refusal install no partial owner', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-native-index-refusal-'));
  let index!: Index;
  t.after(async () => {index?.close(); await rm(directory,{recursive:true});});
  index = await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),
    {create:true,initializeEmpty:true,maxEntries:8,maxWireBytes:4096});
  const original = nativeIndexOriginal();
  prepareNativeIndexOriginal(index,original);
  const before = index.publicationUsage();
  assert.throws(() => commitNativeIndexOriginal(index,{...original,allowance:{objects:0,bytes:0}}),{code:'PublicationStoreCapacity'});
  assert.throws(() => commitNativeIndexOriginal(index,{...original,bindings:[original.bindings[0],original.bindings[0]]}),
    {code:'InvalidDeliveryAttemptIndex'});
  assert.equal(index.nativePublicationIndex(original.key.metadata_key),undefined);
  assert.equal(index.publicationContract(original.body.semantic_cid),undefined);
  assert.deepEqual(index.pendingPublications(),[]);
  assert.deepEqual(index.nativePublicationMaterialReferences(original.bindings[0].material_cid),[]);
  assert.equal(index.publicationUsage().objects,before.objects);
});

for (const phase of ['commit','confirm']) for (const afterCommit of [false,true]) {
test(`native Index ${phase} retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-native-index-unknown-'));
  let index!: Index, armed = false, lost = false;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if(armed && !lost && sql==='COMMIT'){
      lost=true;if(afterCommit)Reflect.apply(exec,this,[sql]);
      throw Object.assign(new Error('lost native Index original reply'),{code:'EIO'});
    }
    return Reflect.apply(exec,this,[sql]);
  });
  t.after(async()=>{armed=false;index?.close();await rm(directory,{recursive:true});});
  index = await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),
    {create:true,initializeEmpty:true,maxEntries:8,maxWireBytes:4096});
  const original = nativeIndexOriginal();
  prepareNativeIndexOriginal(index,original);
  const before = index.publicationUsage();
  if (phase === 'confirm') commitNativeIndexOriginal(index,original);
  const selected = phase === 'confirm' ? index.nativePublicationIndex(original.key.metadata_key) : undefined;
  const mutate = () => phase === 'commit' ? commitNativeIndexOriginal(index,original) : index.confirmNativePublicationIndex(selected!);
  armed = true;
  assert.throws(mutate,error=>(error as OutcomeError).outcome==='unknown'); assert(lost);
  assert.throws(() => index.nativePublicationIndex(original.key.metadata_key),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => commitNativeIndexOriginal(index,nativeIndexOriginal('2')),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  const confirmed = mutate();
  if (phase === 'commit') assert.equal((confirmed as ReturnType<Index['commitNativePublicationIndex']>).created,true,'the SAME initial publication is retained through confirmation');
  assert.deepEqual(index.nativePublicationIndex(original.key.metadata_key)!.body,original.body);
  assert.equal(index.publicationUsage().objects,before.objects+1);
  assert.deepEqual(index.pendingPublications(),[original.inventory]);
});
}

test('native Index material lookup pages only the selected material owners', async t => {
  const directory = await mkdtemp(join(tmpdir(),'actql-native-material-pages-'));
  let index!: Index,armed=false;
  const reads: {args: SQLInputValue[]; rows: unknown[]}[]=[],prepare=DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype,'prepare',function(this: DatabaseSync, sql: string){
    const statement=Reflect.apply(prepare,this,[sql]),all=statement.all;
    if(sql.includes('FROM native_publication_materials m'))t.mock.method(statement,'all',function(this: StatementSync, ...args: SQLInputValue[]){
      const rows=Reflect.apply(all,this,args);if(armed)reads.push({args,rows});return rows;
    });
    return statement;
  });
  t.after(async()=>{armed=false;index?.close();await rm(directory,{recursive:true});});
  index=await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),
    {create:true,initializeEmpty:true,maxEntries:300,maxWireBytes:4096});
  const selected=[];
  for(let n=1;n<=69;n++){
    let original=nativeIndexOriginal(n.toString(16).padStart(64,'0'));
    if(n>65)original={...original,bindings:[{...original.bindings[0],material_cid:'sha256:'+'e'.repeat(64)}]};
    prepareNativeIndexOriginal(index,original);
    commitNativeIndexOriginal(index,original);if(n<=65)selected.push(original.body.semantic_cid);
  }
  armed=true;
  const first=index.nativePublicationMaterialReferences('sha256:'+'d'.repeat(64));
  const last=first.at(-1);
  const second=index.nativePublicationMaterialReferences('sha256:'+'d'.repeat(64),last!.public_index_cid,last!.result_definition_cid);
  assert.deepEqual([first.length,second.length],[64,1]);
  assert.deepEqual([...first,...second].map(row=>row.public_index_cid),selected);
  assert.deepEqual(reads.map(read=>read.rows.length),[64,1]);
  assert(reads.every(read=>read.args[0]==='sha256:'+'d'.repeat(64)));
  assert(first.every(Object.isFrozen)&&Object.isFrozen(first));
  const count=reads.length;
  assert.throws(()=>index.nativePublicationMaterialReferences('sha256:'+'d'.repeat(64),last!.public_index_cid),
    {code:'InvalidDeliveryAttemptIndex'});
  assert.equal(reads.length,count,'invalid partial cursor performs no native read');
});

test('native publication inventory and pending lookup share one commit without a shadow body',async t=>{
  const directory=await mkdtemp(join(tmpdir(),'actql-native-inventory-'));
  let index!: Index,armed=false,commits=0;
  t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if(armed&&sql==='COMMIT')commits++;
    return Reflect.apply(exec,this,[sql]);
  });
  const path=join(directory,'index.sqlite3'),options={create:false,maxEntries:1,maxWireBytes:4096};
  index=await openDeliveryAttemptIndex(path,{...options,create:true});
  index.migrate([]);index.migratePublicationRecovery([]);
  const original={public_index_cid:'sha256:'+'1'.repeat(64),inventory_wire:'{"original":1}'};
  armed=true;index.stageNativePublicationInventory(original);
  assert.equal(commits,1);
  assert.deepEqual(index.pendingPublications(),[original]);
  assert.deepEqual(index.nativePublicationInventory(original.public_index_cid),original);
  index.stageNativePublicationInventory(original);assert.equal(commits,1);
  index.finishPublicationInventory(original);assert.equal(commits,2);
  assert.deepEqual(index.pendingPublications(),[]);
  assert.deepEqual(index.nativePublicationInventories(),[original]);
  assert.throws(()=>index.stageNativePublicationInventory({...original,public_index_cid:'sha256:'+'2'.repeat(64)}),
    {code:'DeliveryAttemptIndexLimit'});
  index.close();index=await openDeliveryAttemptIndex(path,options);
  assert.equal(commits,2,'opening does not rewrite completed originals');
  assert.deepEqual(index.nativePublicationInventory(original.public_index_cid),original);
  assert.throws(()=>index.retireNativePublicationInventory({...original,inventory_wire:'{"different":1}'}),
    {code:'PublicationMetadataInventoryConflict'});
  index.retireNativePublicationInventory(original);assert.equal(commits,3);
  index.retireNativePublicationInventory(original);assert.equal(commits,3);
  assert.deepEqual(index.nativePublicationInventories(),[]);
});

for(const phase of ['stageNativePublicationInventory','finishPublicationInventory','retireNativePublicationInventory'] as const) {
for(const afterCommit of [false,true]) {
test(`native publication inventory ${phase} retains ${afterCommit?'committed':'rolled-back'} Unknown original`,async t=>{
  const directory=await mkdtemp(join(tmpdir(),'actql-native-inventory-unknown-'));
  let index!: Index,armed=false,lost=false;
  t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if(armed&&!lost&&sql==='COMMIT'){
      lost=true;if(afterCommit)Reflect.apply(exec,this,[sql]);
      throw Object.assign(new Error('lost same native inventory reply'),{code:'EIO'});
    }
    return Reflect.apply(exec,this,[sql]);
  });
  index=await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),{create:true,maxEntries:2,maxWireBytes:4096});
  index.migrate([]);index.migratePublicationRecovery([]);
  const original=referenceInventory('1','a','b');
  if(phase!=='stageNativePublicationInventory')index.stageNativePublicationInventory(original);
  armed=true;
  assert.throws(()=>index[phase](original),error=>(error as OutcomeError).outcome==='unknown');
  assert.throws(()=>index.nativePublicationInventory(original.public_index_cid),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(()=>index[phase]({...original,inventory_wire:'{"foreign":1}'}),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  index[phase](original);
  assert.deepEqual(index.nativePublicationInventory(original.public_index_cid),phase==='retireNativePublicationInventory'?undefined:original);
  assert.deepEqual(index.pendingPublications(),phase==='stageNativePublicationInventory'?[original]:[]);
  assert.deepEqual(index.nativePublicationReferenceOwners('holding','sha256:'+'b'.repeat(64)),
    phase==='retireNativePublicationInventory'?[]:[original]);
});
}}

for (const afterCommit of [false,true]) {
  test(`native publication retirement confirms the same ${afterCommit ? 'committed' : 'rolled-back'} removal without refunding twice`,async t => {
    const directory = await mkdtemp(join(tmpdir(),'actql-native-publication-retirement-'));
    let index!: Index, armed = false, lost = false;
    t.after(async () => { index?.close(); await rm(directory,{recursive:true}); });
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string) {
      if (armed && !lost && sql === 'COMMIT') {
        lost = true;
        if (afterCommit) Reflect.apply(exec,this,[sql]);
        throw Object.assign(new Error('lost original metadata removal reply'),{code:'EIO'});
      }
      return Reflect.apply(exec,this,[sql]);
    });
    index = await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),
      {create:true,maxEntries:2,maxWireBytes:4096});
    index.migrate([]);
    // Existing physical-index boundary; no Run/Account/semantic issuer.
    const entry = {semantic_cid:'sha256:'+'1'.repeat(64),name:'run_invocation',wire:'{}',byte_count:2};
    const other = {...entry,semantic_cid:'sha256:'+'2'.repeat(64)};
    index.putPublicationContracts([entry,other],{objects:2,bytes:4});
    armed = true;
    assert.throws(() => index.removePublicationContract(entry),
      error => (error as OutcomeError).outcome === 'unknown');
    assert.throws(() => index.removePublicationContract(other),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
    assert.equal(index.removePublicationContract(entry).objects,1);
    assert.equal(index.publicationUsage().bytes,2);
    assert.equal(index.publicationContract(entry.semantic_cid),undefined);
    assert.deepEqual(index.publicationContract(other.semantic_cid),other);
    assert.equal(index.removePublicationContract(entry).objects,1);
    assert.equal(index.publicationUsage().bytes,2,'idempotent removal does not refill capacity twice');
  });
}

test('same original indexed removal retries after a lost COMMIT reply without decrementing twice', async t => {
  const directory = await mkdtemp(join(tmpdir(),'actql-delivery-index-removal-'));
  let index!: Index;
  t.after(async () => { index?.close(); await rm(directory,{recursive:true}); });
  const original = DatabaseSync.prototype.exec;
  let armed = false, lost = false;
  DatabaseSync.prototype.exec = function(this: DatabaseSync, sql: string) {
    const value = Reflect.apply(original,this,[sql]);
    if (armed && !lost && sql === 'COMMIT') {
      lost = true;
      throw Object.assign(new Error('lost same removal COMMIT reply'),{code:'EIO'});
    }
    return value;
  };
  try { index = await openDeliveryAttemptIndex(join(directory,'index.sqlite3'),
    {create:true,maxEntries:2,maxWireBytes:4096}); }
  finally { DatabaseSync.prototype.exec = original; }
  index.migrate([]);
  // Private physical-index fixture, not a grant/Run issuer or stream dispatch.
  const cid = (value: string) => 'sha256:'+value.repeat(64);
  const row = {logical_key:'one',attempt_cid:cid('1'),grant_cid:cid('2'),
    run_cid:cid('3'),attempt_wire:'{}',grant_wire:'{}'};
  index.claim(row,1);
  index.finish(row.logical_key,row.attempt_cid);
  armed = true;
  assert.throws(() => index.forgetRun(row.run_cid),
    error => (error as OutcomeError).code === 'DeliveryAttemptIndexCommitOutcomeUnknown' && (error as OutcomeError).outcome === 'unknown');
  assert.throws(() => index.claim({...row,logical_key:'replacement'},1),
    {code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => index.forgetRun(cid('4')),{code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
  index.forgetRun(row.run_cid);
  assert.equal(index.lookup(row.logical_key),undefined);
  index.forgetRun(row.run_cid);
  const next = {...row,logical_key:'next',attempt_cid:cid('5')};
  assert.equal(index.claim(next,1).created,true);
  assert.throws(() => index.claim({...next,logical_key:'over-limit',attempt_cid:cid('6')},1),
    {code:'DeliveryGrantUseLimit'});
});

test('joint START retains its initial original in one native claim and no open-time pending scan', async t => {
  const directory = await mkdtemp(join(tmpdir(),'actql-delivery-index-start-'));
  let index!: Index;
  t.after(async () => {index?.close(); await rm(directory,{recursive:true});});
  const original = DatabaseSync.prototype.exec;
  let commits = 0, armed = false;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') commits++;
    return Reflect.apply(original,this,[sql]);
  });
  const path = join(directory,'index.sqlite3');
  index = await openDeliveryAttemptIndex(path,{create:true,maxEntries:2,maxWireBytes:4096});
  index.migrate([]);
  const cid = (value: string) => 'sha256:'+value.repeat(64);
  const row = {logical_key:'one',attempt_cid:cid('1'),grant_cid:cid('2'),
    run_cid:cid('3'),attempt_wire:'{"attempt":1}',grant_wire:'{"grant":1}'};
  const initialWire = '{"initial":1}';
  armed = true;
  assert.equal(index.claim(row,1,initialWire,cid('8')).created,true);
  assert.equal(commits,1);
  assert.deepEqual(index.pending(),[]);
  assert.equal(index.lookup(row.logical_key)!.initial_wire,initialWire);
  assert.deepEqual(index.contract(row.attempt_cid),{name:'delivery_attempt',wire:row.attempt_wire});
  assert.deepEqual(index.contract(row.grant_cid),{name:'result_read_grant',wire:row.grant_wire});
  assert.deepEqual(index.contract(cid('8')),{name:'delivery_record',wire:initialWire});
  assert.equal(index.claim(row,1,initialWire).created,false);
  assert.equal(commits,1,'same claim is not another durable mutation');
  index.close();
  index = await openDeliveryAttemptIndex(path,{create:false,maxEntries:2,maxWireBytes:4096});
  assert.equal(index.lookup(row.logical_key)!.initial_wire,initialWire);
  assert.deepEqual(index.pending(),[]);
  assert.equal(commits,1,'reopening complete metadata does not replay historical claims');
  assert.throws(() => index.claim({...row,logical_key:'two',attempt_cid:cid('4')},1,initialWire),
    {code:'DeliveryGrantUseLimit'});
  index.forgetRun(row.run_cid);
  for(const id of [row.attempt_cid,row.grant_cid,cid('8')]) assert.equal(index.contract(id),undefined);
  assert.equal(index.claim({...row,logical_key:'two',attempt_cid:cid('4')},1,initialWire).created,true);
});

for(const afterCommit of [false,true]) {
  test(`native initial confirmation retains the same original across ${afterCommit?'after':'before'} COMMIT reply loss`,async t=>{
    const directory=await mkdtemp(join(tmpdir(),'actql-delivery-index-confirm-'));
    let index!: Index,armed=false,lost=false;
    t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
    const exec=DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string) {
      if(armed && !lost && sql==='COMMIT') {
        lost=true;
        if(afterCommit) Reflect.apply(exec,this,[sql]);
        throw Object.assign(new Error('lost original initial ACK'),{code:'EIO'});
      }
      return Reflect.apply(exec,this,[sql]);
    });
    const path=join(directory,'index.sqlite3'), options={create:false,maxEntries:2,maxWireBytes:4096};
    index=await openDeliveryAttemptIndex(path,{...options,create:true});
    index.migrate([]);
    const cid=(value: string)=>'sha256:'+value.repeat(64);
    const row={logical_key:'one',attempt_cid:cid('1'),grant_cid:cid('2'),run_cid:cid('3'),
      attempt_wire:'{}',grant_wire:'{}'};
    index.claim(row,1,'{"initial":1}',cid('4'));index.close();
    index=await openDeliveryAttemptIndex(path,options);
    armed=true;
    assert.throws(()=>index.confirmRecord(row.attempt_cid,cid('4'),'{"initial":1}'),
      error=>(error as OutcomeError).code==='DeliveryAttemptIndexCommitOutcomeUnknown' && (error as OutcomeError).outcome==='unknown');
    assert.throws(()=>index.confirmRecord(row.attempt_cid,cid('4'),'different'),
      {code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
    assert.throws(()=>index.claim({...row,logical_key:'replacement',attempt_cid:cid('5')},1),
      {code:'DeliveryAttemptIndexCommitOutcomeUnknown'});
    assert.equal(index.confirmRecord(row.attempt_cid,cid('4'),'{"initial":1}'),true);
    index.close();
    const database=new DatabaseSync(path,{readOnly:true});
    try {
      assert.equal(database.prepare('SELECT ack_revision FROM initial_records').get()!.ack_revision,afterCommit?3:2);
      assert.equal(database.prepare('SELECT uses FROM grant_uses').get()!.uses,1);
    } finally {database.close();}
  });
}

test('native completion CAS and retirement retain the other original Run and exact grant use',async t=>{
  const directory=await mkdtemp(join(tmpdir(),'actql-delivery-index-end-retirement-'));
  let index!: Index;
  t.after(async()=>{index?.close();await rm(directory,{recursive:true});});
  const path=join(directory,'index.sqlite3');
  index=await openDeliveryAttemptIndex(path,{create:true,maxEntries:2,maxWireBytes:4096});
  index.migrate([]);
  const cid=(value: string)=>'sha256:'+value.repeat(64);
  const row={logical_key:'one',attempt_cid:cid('1'),grant_cid:cid('2'),run_cid:cid('3'),
    attempt_wire:'{}',grant_wire:'{}'};
  const other={...row,logical_key:'other',attempt_cid:cid('7'),run_cid:cid('8')};
  index.claim(row,2,'{"initial":1}',cid('4'));
  index.claim(other,2,'{"initial":2}',cid('9'));
  const end={attempt_cid:row.attempt_cid,prior_cid:cid('4'),record_cid:cid('5'),
    record_wire:'{"end":1}',receipt_cid:cid('6'),receipt_wire:'{"receipt":1}'};
  assert.throws(()=>index.complete({...end,prior_cid:cid('9')}),{code:'DeliveryRecordConflict'});
  index.complete(end);
  assert.throws(()=>index.complete({...end,receipt_wire:'{"receipt":2}'}),{code:'DeliveryRecordConflict'});
  index.complete({...end,attempt_cid:other.attempt_cid,prior_cid:cid('9'),record_cid:cid('a'),
    record_wire:'{"end":2}',receipt_cid:cid('b'),receipt_wire:'{"receipt":2}'});
  index.forgetRun(row.run_cid);
  for(const id of [row.attempt_cid,cid('4'),cid('5'),cid('6')]) assert.equal(index.contract(id),undefined);
  assert.equal(index.completion(other.attempt_cid)!.record_cid,cid('a'));
  assert.equal(index.contract(cid('b'))!.wire,'{"receipt":2}');
  index.close();
  const database=new DatabaseSync(path,{readOnly:true});
  try {
    assert.equal(database.prepare('SELECT entries FROM coverage').get()!.entries,1);
    assert.equal(database.prepare('SELECT uses FROM grant_uses').get()!.uses,1);
    assert.equal(database.prepare('SELECT count(*) AS n FROM completions').get()!.n,1);
  } finally {database.close();}
});
