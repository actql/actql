import assert from 'node:assert/strict';
import fs from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {syncBuiltinESMExports} from 'node:module';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {openSqliteCoordinatorDispatchJournal} from './sqlite-coordinator-journal.mjs';

type Journal = ReturnType<typeof openSqliteCoordinatorDispatchJournal>;
type InspectionFailure = Error & {
  code: string;
  cleanupHandle: {status(): {pending: boolean}; retry(): {pending: boolean}};
};

async function fixture() {
  const scratch=await createOwnedScratch({parent:fileURLToPath(new URL('../../_build/',import.meta.url)),
    prefix:'coordinator-inspection-bound-',label:'original bounded Coordinator inspection'});
  const directory=join(scratch.path,'original');
  const options={coordinatorAuthority:'original-coordinator'};
  const first=openSqliteCoordinatorDispatchJournal(directory,options);first.close();
  return {scratch,directory,options};
}

test('Coordinator startup distinguishes bounded inspection refusal from existing format and preserves bytes',async()=>{
  const{scratch,directory,options}=await fixture();
  const path=join(directory,'coordinator-dispatch-journal.sqlite3');
  const original=fs.readFileSync(path);
  const held: {journal?: Journal} = {};
  try{
    assert.throws(()=>{held.journal=openSqliteCoordinatorDispatchJournal(directory,{...options,maxInspectionBytes:1});},
      {code:'CoordinatorJournalInspectionUnavailable'});
    assert.deepEqual(fs.readFileSync(path),original);
    fs.writeFileSync(join(directory,'retained-unrelated'),'same-unrelated-original');
    assert.throws(()=>{held.journal=openSqliteCoordinatorDispatchJournal(directory,{...options,maxInspectionEntries:1});},
      {code:'CoordinatorJournalInspectionUnavailable'});
    assert.deepEqual(fs.readFileSync(path),original);
    held.journal=openSqliteCoordinatorDispatchJournal(directory,{...options,maxInspectionBytes:original.length,
      maxInspectionEntries:fs.readdirSync(directory).length});
    held.journal.close();delete held.journal;
    assert.equal(fs.readFileSync(join(directory,'retained-unrelated'),'utf8'),'same-unrelated-original');
  }finally{held.journal?.close();}
  scratch.passed();
});

test('Coordinator pending Dir cleanup keeps the same original receiver before any database handoff',async()=>{
  const{scratch,directory,options}=await fixture();
  const open=fs.opendirSync;
  let allow=false,reads=0,closes=0;
  const held: {journal?: Journal; failure?: InspectionFailure} = {};
  fs.opendirSync=function(path,settings){
    assert.equal(path,directory);assert.deepEqual(settings,{bufferSize:1});
    const original: ReturnType<typeof open>=Reflect.apply(open,fs,[path,settings]);
    const close=original.closeSync,read=original.readSync;
    original.closeSync=function(){assert.equal(this,original);closes++;
      return allow?Reflect.apply(close,original,[]):false;};
    original.readSync=function(){reads++;original.closeSync=()=>undefined;
      return Reflect.apply(read,original,[]);};
    return original;
  };
  syncBuiltinESMExports();
  try{
    assert.throws(()=>{held.journal=openSqliteCoordinatorDispatchJournal(directory,options);},cause=>{
      const failure=cause as InspectionFailure;
      held.failure=failure;
      return failure.code==='CoordinatorJournalInspectionCleanupPending';
    });
    const acquiredReads=reads;
    const failure=held.failure;
    assert.ok(failure);
    assert.equal(failure.cleanupHandle.status().pending,true);
    assert.equal(failure.cleanupHandle.retry().pending,true);
    allow=true;assert.equal(failure.cleanupHandle.retry().pending,false);
    assert.equal(closes,3);assert.equal(reads,acquiredReads);
  }finally{
    allow=true;if(held.failure?.cleanupHandle.status().pending)held.failure.cleanupHandle.retry();
    held.journal?.close();fs.opendirSync=open;syncBuiltinESMExports();
  }
  scratch.passed();
});
