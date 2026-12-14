import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readdir, readFile, rm, type FileHandle} from 'node:fs/promises';
import fsPromises from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join, sep} from 'node:path';
import type {Stats, PathLike} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {createHash, type BinaryLike} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {DatabaseSync, type SQLInputValue, type StatementSync} from 'node:sqlite';
import {
  interceptPublicationDirectorySync,
  openCombinedWorkspaceContent,
} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type Store = Awaited<ReturnType<typeof openCombinedWorkspaceContent>>;
type PendingPublication = Error & {
  cleanupPending?: boolean;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<{pending: boolean}>};
};
const recovery = fileURLToPath(new URL('./semantic-publication-recovery.fixture.mjs', import.meta.url));
const control = createPublicationContractControlFixture();
const cid = (text: BinaryLike) => `sha256:${createHash('sha256').update(text).digest('hex')}`;
const contract = control.seal('run_invocation', JSON.stringify({
  version: 'actql-run-invocation/0.1', invocation_template_cid: cid('template'),
  observation_set_cid: cid('observations'),
}));
const configuration = (directory: string) => ({directory,
  capacityBytes: 1048576, maxObjectBytes: 65536, maxObjects: 100,
  maxContractNodes: 4096, maxContractDepth: 64});
const aliasPath = (directory: string, identity: string) => join(directory, 'publication', 'contracts', identity.slice(7) + '.json');
const objectPath = (directory: string, wire: string) => join(directory, 'publication', 'objects', cid(wire).slice(7));

function physicalObjects(directory: string) {
  const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try { return Number(database.prepare('SELECT count(*) AS objects FROM physical_objects').get()!.objects); }
  finally { database.close(); }
}

test('semantic metadata shares one acknowledged dirty and sealed quota lifetime across durable preparations', async t => {
  const directory=await mkdtemp(join(tmpdir(),'actql-semantic-quota-lifetime-'));
  let store: Store | undefined, header: string | undefined;
  let armed=false;
  let inspectingInventory = false;
  const inventoryWrites: string[] = [];
  const writesInventory = /\b(?:INSERT(?:\s+OR\s+\w+)?\s+INTO|DELETE\s+FROM|UPDATE)\s+physical_objects\b/iu;
  const acknowledgedHeaders: string[]=[];
  t.after(async()=>{armed=false;await store?.close();await rm(directory,{recursive:true});});
  const exec=DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype,'exec',function(this: DatabaseSync, sql: string){
    if (inspectingInventory && writesInventory.test(sql)) inventoryWrites.push(sql);
    const result=exec.call(this,sql);
    if(armed){
      if(sql==='BEGIN IMMEDIATE'||sql==='ROLLBACK')header=undefined;
      if(sql==='PRAGMA user_version=1'||sql==='PRAGMA user_version=0'){
        assert.equal(this.isTransaction,true,'the quota header belongs to the original native transaction');
        header=sql;
      }
      if(sql==='COMMIT'){
        assert.equal(this.isTransaction,false);
        if(header!==undefined)acknowledgedHeaders.push(header);
        header=undefined;
      }
    }
    return result;
  });
  store=await openCombinedWorkspaceContent(configuration(directory));
  armed=true;
  const originals: Array<typeof contract> = [];
  for(let i=0;i<3;i++){
    const value=control.seal('run_invocation',JSON.stringify({version:'actql-run-invocation/0.1',
      invocation_template_cid:cid('template-'+i),observation_set_cid:cid('observations-'+i)}));
    const previous = originals.at(-1);
    if (previous !== undefined) {
      const before = store.status();
      await assert.rejects(store.putSemantic(value.wire, previous.identity),
        {code: 'PublicationSemanticIdentityConflict'});
      assert.deepEqual(store.status(), before);
      assert.deepEqual(await readFile(aliasPath(directory, previous.identity)), Buffer.from(previous.wire));
    }
    const published = await store.putSemantic(value.wire, value.identity);
    assert.equal(published.semanticCid, value.identity);
    assert.deepEqual(await readFile(aliasPath(directory, value.identity)), Buffer.from(value.wire));
    originals.push(value);
  }
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1'],
    'durable semantic preparation/settlement transactions are separate from the one quota dirty mark');
  assert.equal(store.status().objectCount,3);
  await store.close();
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1','PRAGMA user_version=0'],
    'one real atomic quota seal follows all original physical ACKs at close');
  armed=false;
  const database=new DatabaseSync(join(directory,'state','client.sqlite3'),{readOnly:true});
  try{
    assert.equal(database.prepare('PRAGMA user_version').get()?.user_version,0);
    assert.equal(database.prepare('SELECT objects FROM physical_object_usage').get()?.objects,3);
    assert.equal(database.prepare('SELECT count(*) AS n FROM physical_objects').get()?.n,3);
  }finally{database.close();}
  const inventoryReads: string[] = [];
  const prepare = DatabaseSync.prototype.prepare;
  const prepareHook = t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (/\bFROM\s+physical_objects\b/iu.test(sql) && !/\bWHERE\s+cid\s*=\s*\?/iu.test(sql)) {
      for (const method of ['all', 'get', 'iterate'] as const) {
        const read = statement[method];
        t.mock.method(statement, method, function(this: StatementSync, ...args: SQLInputValue[]) {
          inventoryReads.push(sql);
          return Reflect.apply(read, this, args);
        });
      }
    }
    if (writesInventory.test(sql)) {
      const run = statement.run;
      t.mock.method(statement, 'run', function(this: StatementSync, ...args: SQLInputValue[]) {
        inventoryWrites.push(sql);
        return Reflect.apply(run, this, args);
      });
    }
    return statement;
  });
  try {
    armed = true;
    inspectingInventory = true;
    for (let reopen = 0; reopen < 2; reopen++) {
      store = await openCombinedWorkspaceContent(configuration(directory));
      for (const value of originals) {
        assert.deepEqual(await readFile(aliasPath(directory, value.identity)), Buffer.from(value.wire));
        assert.deepEqual(await readFile(objectPath(directory, value.wire)), Buffer.from(value.wire));
      }
      assert.equal(store.status().objectCount, 3);
      await store.close();
    }
  } finally {
    inspectingInventory = false;
    prepareHook.mock.restore();
  }
  assert.deepEqual(inventoryReads, [], 'a clean open never reads the physical inventory');
  assert.deepEqual(inventoryWrites, [], 'a clean open never rewrites the physical inventory');
  assert.deepEqual(acknowledgedHeaders,['PRAGMA user_version=1','PRAGMA user_version=0'],
    'read-only opening, selected reads and close do not dirty or seal physical quota');
});

test('only an actually unsealed physical quota lifetime audits its bounded objects on reopen', async t => {
  const directory=await mkdtemp(join(tmpdir(),'actql-semantic-quota-unclean-'));
  let store: Store | undefined;
  t.after(async()=>{await store?.close();await rm(directory,{recursive:true});});
  const selected={...configuration(directory),maxObjects:3};
  const child=spawnSync(process.execPath,[recovery,JSON.stringify({cut:'unsealed-quota',selection:selected})],
    {encoding:'utf8',timeout:10000,maxBuffer:65536});
  assert.equal(child.status,0,child.stderr);const original=JSON.parse(child.stdout);
  const database=new DatabaseSync(join(directory,'state','client.sqlite3'),{readOnly:true});
  try{
    assert.equal(database.prepare('PRAGMA user_version').get()?.user_version,1);
    assert.equal(database.prepare('SELECT objects FROM physical_object_usage').get()?.objects,0,
      'the unsealed derived snapshot is not a fresh quota grant');
  }finally{database.close();}
  await assert.rejects(openCombinedWorkspaceContent({...selected,maxObjects:2}),{code:'PublicationStoreObjectLimit'});
  const originalLstat=fsPromises.lstat;let observed=0;
  fsPromises.lstat=(async function(this: typeof fsPromises, ...args: Parameters<typeof fsPromises.lstat>){
    const [path] = args;
    if(String(path).startsWith(join(directory,'publication','objects')+sep))observed++;
    return Reflect.apply(originalLstat,this,args);
  }) as typeof fsPromises.lstat;
  syncBuiltinESMExports();
  try{
    store=await openCombinedWorkspaceContent(selected);
    assert.equal(observed,3,'only explicit unclean recovery audits physical extents');
    assert.equal(store.status().storedBytes,original.storedBytes);assert.equal(store.status().objectCount,3);
    await store.close();observed=0;
    store=await openCombinedWorkspaceContent(selected);
    assert.equal(observed,0,'clean ordinary opening never repeats that history census');
  }finally{fsPromises.lstat=originalLstat;syncBuiltinESMExports();}
});

test('semantic metadata commits its payload and final names without intermediate custody persistence', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-commit-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const synced: string[] = [];
  store = await openCombinedWorkspaceContent(configuration(directory));
  interceptPublicationDirectorySync(t, directory, async (path, sync) => { synced.push(path); await sync(); });
  const originalOpen = fsPromises.open;
  let fileSyncs = 0, fileCloses = 0;
  fsPromises.open = async function(...args) {
    const [path] = args;
    const handle = await originalOpen(...args);
    if (String(path).startsWith(join(directory, 'publication', 'staging') + sep)) {
      const sync = handle.sync, close = handle.close;
      handle.sync = function() { fileSyncs++; return Reflect.apply(sync, this, []); };
      handle.close = function() { fileCloses++; return Reflect.apply(close, this, []); };
    }
    return handle;
  };
  syncBuiltinESMExports();
  try {
    synced.length = 0;
    const stored = await store.putSemantic(contract.wire, contract.identity);
    assert.equal(stored.semanticCid, contract.identity);
    assert.equal(fileSyncs, 1, 'only the original immutable payload is file-synced');
    assert.equal(fileCloses, 1, 'its same native FD closes before publication');
    assert.deepEqual(synced.map(path => path.slice(join(directory, 'publication').length + 1)),
      ['objects', 'contracts']);
    assert.deepEqual(await readdir(join(directory, 'publication', 'prepared-custody')), []);
    assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
    assert.equal(store.status().objectCount, 1);
    assert.equal(store.status().storedBytes, Buffer.byteLength(contract.wire));
    const alias = aliasPath(directory, contract.identity);
    const physical = await fsPromises.stat(objectPath(directory, contract.wire), {bigint: true});
    const linked = await fsPromises.stat(alias, {bigint: true});
    assert.deepEqual([linked.dev, linked.ino], [physical.dev, physical.ino]);
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));

    const exec = DatabaseSync.prototype.exec;
    let repeatedCommits = 0;
    const repeat = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = Reflect.apply(exec, this, [sql]);
      if (sql === 'COMMIT') repeatedCommits++;
      return result;
    });
    try {
      for (let attempt = 0; attempt < 2; attempt++) {
        assert.deepEqual(await store.putSemantic(contract.wire, contract.identity), {
          semanticCid: contract.identity,
          physical: {...stored.physical, created: false},
          created: false,
        });
      }
      assert.equal(repeatedCommits, 0);
    } finally {
      repeat.mock.restore();
    }
    assert.equal(fileSyncs, 1);
    assert.equal(store.status().objectCount, 1);
    assert.equal(store.status().storedBytes, Buffer.byteLength(contract.wire));
    const retained = await fsPromises.stat(alias, {bigint: true});
    assert.deepEqual([retained.dev, retained.ino], [linked.dev, linked.ino]);
    assert.deepEqual(await readFile(alias), Buffer.from(contract.wire));
    await store.close();
    assert.equal(physicalObjects(directory), 1, 'close seals exactly the one acknowledged physical allocation');
  } finally {
    fsPromises.open = originalOpen;
    syncBuiltinESMExports();
  }
});

test('semantic publication rolls back a refused physical preparation before the same body can retry', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-preparation-refusal-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const prepare = DatabaseSync.prototype.prepare;
  const exec = DatabaseSync.prototype.exec;
  const failure = Object.assign(new Error('refused semantic preparation row'), {code: 'EIO'});
  const attempts: SQLInputValue[][] = [];
  const outcomes: string[] = [];
  const pending = new Set<DatabaseSync>();
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (sql === 'INSERT INTO physical_object_preparations VALUES(?,?,?,?,?)') {
      const owner = this;
      const run = statement.run;
      t.mock.method(statement, 'run', function(this: StatementSync, ...args: SQLInputValue[]) {
        const result = Reflect.apply(run, this, args);
        assert.equal(result.changes, 1);
        attempts.push(args);
        pending.add(owner);
        if (attempts.length === 1) throw failure;
        return result;
      });
    }
    return statement;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if ((sql === 'ROLLBACK' || sql === 'COMMIT') && pending.delete(this)) outcomes.push(sql);
    return result;
  });

  store = await openCombinedWorkspaceContent(configuration(directory));
  await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => error === failure);
  assert.deepEqual(outcomes, ['ROLLBACK']);
  assert.equal(store.status().objectCount, 0);
  assert.equal(store.status().storedBytes, 0);
  for (const area of ['objects', 'contracts', 'staging']) {
    assert.deepEqual(await readdir(join(directory, 'publication', area)), []);
  }
  const observed = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    assert.deepEqual(observed.prepare('SELECT cid FROM physical_object_preparations').all(), []);
  } finally { observed.close(); }

  await store.putSemantic(contract.wire, contract.identity);
  assert.deepEqual(outcomes, ['ROLLBACK', 'COMMIT']);
  const original = [cid(contract.wire), Buffer.byteLength(contract.wire), contract.identity];
  assert.deepEqual(attempts.map(([physicalCid, bytes, , , identity]) => [physicalCid, bytes, identity]),
    [original, original]);
  assert.equal(store.status().objectCount, 1);
  assert.equal(store.status().storedBytes, Buffer.byteLength(contract.wire));
  assert.deepEqual(await readFile(aliasPath(directory, contract.identity)), Buffer.from(contract.wire));
});

test('semantic metadata retains the same failed native close before publication or capacity retirement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-close-'));
  let store: Store | undefined, retained: FileHandle | undefined, originalFailure: PendingPublication | undefined;
  let refuse = true;
  t.after(async () => {
    refuse = false;
    await originalFailure?.cleanupHandle.retry();
    await store?.close();
    await rm(directory, {recursive: true});
  });
  store = await openCombinedWorkspaceContent(configuration(directory));
  const originalOpen = fsPromises.open;
  let acquisitions = 0;
  fsPromises.open = async function(...args) {
    const [path] = args;
    const handle = await originalOpen(...args);
    if (String(path).startsWith(join(directory, 'publication', 'staging') + sep)) {
      acquisitions++;
      retained = handle;
      const close = handle.close;
      // A false completion is the deliberate invalid close response.
      handle.close = (function(this: FileHandle) {
        return refuse ? Promise.resolve(false) : close.call(this);
      }) as FileHandle['close'];
    }
    return handle;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => {
      originalFailure = error as PendingPublication;
      return originalFailure.cleanupPending === true && originalFailure.cleanupHandle.status().pending === true;
    });
    assert(retained && originalFailure);
    assert.ok(retained.fd >= 0);
    assert.equal(store.status().objectCount, 1, 'the original writer still holds its object reservation');
    assert.equal(physicalObjects(directory), 0, 'reserved capacity is not a published object');
    assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')), []);
    await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
    refuse = false;
    assert.equal((await originalFailure.cleanupHandle.retry()).pending, false);
    assert.equal(retained.fd, -1);
    assert.equal(acquisitions, 1, 'cleanup never reopens or repeats a write');
    assert.equal(physicalObjects(directory), store.status().objectCount);
  } finally {
    fsPromises.open = originalOpen;
    syncBuiltinESMExports();
  }
});

test('a lost original object-link reply retires only its same generation after actual unlink acknowledgement', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-link-reply-'));
  let store: Store, selectedObject: PathLike | undefined, originalState: Stats | undefined;
  let retirementAcked = false;
  const retirement: string[] = [];
  store = await openCombinedWorkspaceContent({...configuration(directory), maxObjects: 1});
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
      const retiring = path === join(directory, 'publication', 'objects') && retirement.includes('unlink-returned') && !retirementAcked;
      if (retiring) assert.equal(store.status().objectCount, 1, 'unlink alone cannot release the original quota');
      await sync();
      if (retiring) {retirement.push('objects-directory-ack'); retirementAcked = true;}
  });
  t.after(async () => { await store.close(); await rm(directory, {recursive: true}); });
  const originalLink = fsPromises.link, originalUnlink = fsPromises.unlink;
  const primary = Object.assign(new Error('lost original link reply'), {code: 'EIO'});
  let lost = false;
  fsPromises.link = async function(from, to) {
    const result = await originalLink(from, to);
    if (!lost && String(to).startsWith(join(directory, 'publication', 'objects') + sep)) {
      lost = true;
      selectedObject = to;
      originalState = await fsPromises.lstat(to);
      throw primary;
    }
    return result;
  };
  fsPromises.unlink = async function(path) {
    if (path === selectedObject) {
      const state = await fsPromises.lstat(path);
      assert(originalState);
      assert.equal(state.dev, originalState.dev);
      assert.equal(state.ino, originalState.ino);
      retirement.push('same-generation-unlink');
    }
    const result = await originalUnlink(path);
    if (path === selectedObject) retirement.push('unlink-returned');
    return result;
  };
  syncBuiltinESMExports();
  try {
    await assert.rejects(store.putSemantic(contract.wire, contract.identity), error => error === primary);
    assert.equal(lost, true);
    assert.deepEqual(retirement, ['same-generation-unlink', 'unlink-returned', 'objects-directory-ack']);
    assert.equal(store.status().objectCount, 0,
      'only the confirmed original reclamation releases its charge');
    assert.equal(physicalObjects(directory), store.status().objectCount);
    assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), []);
    assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')), []);
    const stored = await store.putSemantic(contract.wire, contract.identity);
    assert('physical' in stored);
    assert.equal(stored.physical.created, true, 'a completed reclamation is not an existing adopted allocation');
    assert.equal(store.status().objectCount, 1);
  } finally {
    fsPromises.link = originalLink;
    fsPromises.unlink = originalUnlink;
    syncBuiltinESMExports();
  }
});

test('cold recovery reclaims only the acknowledged unpublished original before new admission', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-cold-'));
  let store: Store | undefined;
  t.after(async () => { await store?.close(); await rm(directory, {recursive: true}); });
  const selected = {...configuration(directory), maxObjects: 2};
  const completed = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('completed template'),
    observation_set_cid: cid('observations'),
  }));
  const completedAlias = aliasPath(directory, completed.identity);
  const completedObject = objectPath(directory, completed.wire);
  store = await openCombinedWorkspaceContent(selected);
  await store.putSemantic(completed.wire, completed.identity);
  const completedState = await fsPromises.lstat(completedObject);
  await store.close();
  store = undefined;
  const child = spawnSync(process.execPath, [recovery, JSON.stringify({
    cut: 'before-publish', selection: selected, identity: contract.identity, wire: contract.wire,
  })], {encoding: 'utf8', timeout: 10000, maxBuffer: 65536});
  assert.equal(child.status, 0, child.stderr);
  assert.equal(child.signal, null);
  assert.equal(child.stdout, 'ORIGINAL_OBJECT_DURABLE');
  assert.deepEqual(await readdir(join(directory, 'publication', 'contracts')),
    [completed.identity.slice(7) + '.json']);
  const originalObject = objectPath(directory, contract.wire);
  const originalState = await fsPromises.lstat(originalObject);
  assert.deepEqual(await fsPromises.readFile(originalObject), Buffer.from(contract.wire));
  const originalUnlink = fsPromises.unlink, retirement: string[] = [];
  let retirementAcked = false;
  fsPromises.unlink = async function(path) {
    if (path === originalObject) {
      const state = await fsPromises.lstat(path);
      assert.equal(state.dev, originalState.dev);
      assert.equal(state.ino, originalState.ino);
      retirement.push('same-generation-unlink');
    }
    const result = await originalUnlink(path);
    if (path === originalObject) retirement.push('unlink-returned');
    return result;
  };
  syncBuiltinESMExports();
  interceptPublicationDirectorySync(t, directory, async (path, sync) => {
    await sync();
    if (path === join(directory, 'publication', 'objects') && retirement.includes('unlink-returned') && !retirementAcked) {
      retirement.push('objects-directory-ack'); retirementAcked = true;
    }
  });
  try {
    store = await openCombinedWorkspaceContent(selected);
  } finally {
    fsPromises.unlink = originalUnlink;
    syncBuiltinESMExports();
  }
  assert.deepEqual(retirement, ['same-generation-unlink', 'unlink-returned', 'objects-directory-ack']);
  assert.equal(store.status().objectCount, 1);
  assert.equal(store.status().storedBytes, Buffer.byteLength(completed.wire));
  assert.deepEqual(await readdir(join(directory, 'publication', 'objects')), [cid(completed.wire).slice(7)]);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
  await assert.rejects(store.putSemantic(contract.wire, completed.identity),
    {code: 'PublicationSemanticIdentityConflict'});
  assert.equal(store.status().objectCount, 1);
  const stored = await store.putSemantic(contract.wire, contract.identity);
  assert('physical' in stored);
  assert.equal(stored.physical.created, true);
  assert.equal(store.status().objectCount, 2);
  const extra = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('extra template'),
    observation_set_cid: cid('observations'),
  }));
  await assert.rejects(store.putSemantic(extra.wire, extra.identity), {code: 'PublicationStoreObjectLimit'});
  await store.close();
  store = undefined;

  store = await openCombinedWorkspaceContent(selected);
  assert.equal(store.status().objectCount, 2);
  assert.equal(store.status().storedBytes, Buffer.byteLength(completed.wire) + Buffer.byteLength(contract.wire));
  assert.deepEqual(await readFile(completedAlias), Buffer.from(completed.wire));
  assert.deepEqual(await readFile(aliasPath(directory, contract.identity)), Buffer.from(contract.wire));
  const retainedState = await fsPromises.lstat(completedObject);
  assert.deepEqual([retainedState.dev, retainedState.ino], [completedState.dev, completedState.ino]);
  assert.deepEqual(await readdir(join(directory, 'publication', 'staging')), []);
});
