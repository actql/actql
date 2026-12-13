import assert from 'node:assert/strict';
import fs from 'node:fs';
import {createHash, type BinaryLike} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {prepareLocalPublicationStoreOwnership, closePreparedLocalPublicationStoreOwnership}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import schemaSupport from './host-journal-schema-support.cjs';

type CloseableJournal = Readonly<{close(): void}>;
const selectedSchema = {
  maxDatabaseBytes: 4194304,
  primarySchemaLimits: {maxSchemaBytes: 65536, maxSchemaEntries: 128,
    maxSchemaPages: 256, maxWalFrames: 8192},
  primarySchemaSqlSupport: schemaSupport.sql,
};

async function fixture() {
  const scratch=await createOwnedScratch({parent:fileURLToPath(new URL('../../_build/',import.meta.url)),
    prefix:'journal-fresh-schema-',label:'original Journal schema initialization',preserve:true});
  return {scratch,directory:join(scratch.path,'requests')};
}

function inspectDatabase<Result>(directory: string, read: (database: DatabaseSync) => Result) {
  const database=new DatabaseSync(join(directory,'client-requests.sqlite3'));
  try {return read(database);} finally {database.close();}
}
const schema = (database: DatabaseSync) =>database.prepare(`SELECT type,name,sql FROM sqlite_master
  WHERE sql IS NOT NULL ORDER BY type,name`).all().map(row=>({...row}));
const databaseBytes = (directory: string) =>fs.readFileSync(join(directory,'client-requests.sqlite3'));
const digest = (value: BinaryLike) =>createHash('sha256').update(value).digest('hex');

function retainedDirectory(directory: string) {
  return fs.readdirSync(directory).sort().map(name => {
    const path = join(directory, name);
    const {dev, ino} = fs.lstatSync(path, {bigint: true});
    return {name, dev, ino, sha256: digest(fs.readFileSync(path))};
  });
}

test('owned Journal reopens a current original without a database or WAL copy', async () => {
  const {scratch, directory} = await fixture();
  const owner = await prepareLocalPublicationStoreOwnership(join(scratch.path, 'publication'));
  const originalMkdtemp = fs.mkdtempSync, originalOpen = DatabaseSync.prototype.open;
  let copies = 0;
  const originalPaths: (string | null)[] = [];
  try {
    openClientRequestJournal(directory, selectedSchema, owner).close();
    assert.equal(fs.existsSync(join(directory, 'client-requests.sqlite3-wal')), false);
    const before = retainedDirectory(directory);
    fs.mkdtempSync = function (prefix, ...args) {
      if (String(prefix).endsWith('actql-journal-format-')) copies++;
      return Reflect.apply(originalMkdtemp, fs, [prefix, ...args]);
    };
    DatabaseSync.prototype.open = function (...args) {
      const opened = Reflect.apply(originalOpen, this, args);
      originalPaths.push(this.location('main'));
      return opened;
    };
    syncBuiltinESMExports();
    openClientRequestJournal(directory, selectedSchema, owner).close();
    assert.equal(copies, 0);
    assert.deepEqual(originalPaths, Array(2).fill(join(fs.realpathSync(directory), 'client-requests.sqlite3')));
    assert.deepEqual(retainedDirectory(directory), before);
  } finally {
    fs.mkdtempSync = originalMkdtemp;
    DatabaseSync.prototype.open = originalOpen;
    syncBuiltinESMExports();
    assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, false);
  }
  scratch.passed();
});

for(const stage of ['before-commit','after-commit','partial-markers','after-directory-ack']) {
  test('abrupt fresh initialization at '+stage+' preserves original state for the next open',async()=>{
    const {scratch,directory}=await fixture();
    const childSource=`
      import {DatabaseSync} from 'node:sqlite';
      import fs from 'node:fs';
      import {syncBuiltinESMExports} from 'node:module';
      import {openClientRequestJournal} from ${JSON.stringify(new URL('./client-request-journal.mjs',import.meta.url).href)};
      const directory=${JSON.stringify(directory)},stage=${JSON.stringify(stage)};
      const exec=DatabaseSync.prototype.exec,open=fs.openSync,fsync=fs.fsyncSync;
      let markers=0;
      DatabaseSync.prototype.exec=function(sql){
        if(sql==='COMMIT'&&stage==='before-commit')process.exit(73);
        const result=Reflect.apply(exec,this,[sql]);
        if(sql==='COMMIT'&&stage==='after-commit')process.exit(73);
        return result;
      };
      fs.openSync=function(path,...args){
        const fd=Reflect.apply(open,fs,[path,...args]);
        if(typeof path==='string'&&path.startsWith(directory+'/')&&args[0]==='wx'&&++markers===3&&stage==='partial-markers')process.exit(73);
        return fd;
      };
      fs.fsyncSync=function(fd){
        const result=Reflect.apply(fsync,fs,[fd]);
        if(fs.fstatSync(fd).isDirectory()&&stage==='after-directory-ack')process.exit(73);
        return result;
      };
      syncBuiltinESMExports();
      openClientRequestJournal(directory);
      process.exit(74);
    `;
    const child=spawnSync(process.execPath,['--input-type=module','--eval',childSource],{
      encoding:'utf8',timeout:10000,maxBuffer:1024*1024,env:{...process.env,NODE_OPTIONS:''}});
    assert.equal(child.error,undefined);assert.equal(child.signal,null);
    assert.equal(child.status,73,child.stderr);
    const before=databaseBytes(directory),entries=fs.readdirSync(directory).sort();
    const committed=stage==='after-directory-ack' ? inspectDatabase(directory,database=>({
      schema:schema(database),
      tables:schema(database).filter(row=>row.type==='table').map(({name})=>({name,
        rows:database.prepare(`SELECT * FROM "${(name as string).replaceAll('"','""')}"`).all()})),
    })) : undefined;
    let journal: CloseableJournal | undefined;
    try {
      if(stage==='after-directory-ack')journal=openClientRequestJournal(directory);
      else assert.throws(()=>{journal=openClientRequestJournal(directory);},{code:'UnknownClientRequestJournalFormat'});
    } finally {journal?.close();}
    if(stage!=='after-directory-ack'){
      assert.equal(digest(databaseBytes(directory)),digest(before));
      assert.deepEqual(fs.readdirSync(directory).sort(),entries);
    } else {
      // A completed directory ACK permits reopening the exact committed
      // schema and rows. SQLite may checkpoint its physical WAL on reopen.
      assert.deepEqual(inspectDatabase(directory,database=>({
        schema:schema(database),
        tables:schema(database).filter(row=>row.type==='table').map(({name})=>({name,
          rows:database.prepare(`SELECT * FROM "${(name as string).replaceAll('"','""')}"`).all()})),
      })),committed);
    }
    scratch.passed();
  });
}
