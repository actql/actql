import test from 'node:test';
import assert from 'node:assert/strict';
import {retainDispatchPreparationHost as retain, releaseDispatchPreparationHost as release}
  from './client-dispatch-cleanup.mjs';

type PreparationEntry = Parameters<typeof retain>[0];
type PreparationRuntime = Parameters<typeof retain>[1];
const ok = <Value,>(_0: Value) => ({$tag: 1, _0});

test('Host holder uses exact original and returns once after clearing local aliases', () => {
  const prepared = {}, holder = {}, run = {}, request = {}, entry: PreparationEntry = {};
  let returned = 0;
  const moon: PreparationRuntime = {
    clientProgramInstalledManagedPreparationBorrow(r,p,q) {assert.equal(r,run); assert.equal(p,prepared); assert.equal(q,request); return ok(holder);},
    clientProgramPreparationBorrowRead(h) {assert.equal(h,holder); return prepared;},
    clientProgramPreparationBorrowReturn(h) {assert.equal(h,holder); assert.equal(entry.preparationHostBorrow,undefined); returned++; return ok(false);},
  };
  retain(entry,moon,run,prepared,request,true);
  assert.equal(entry.preparationHostBorrow,holder);
  assert.throws(()=>retain(entry,moon,run,prepared,request,true),/Duplicate/);
  release(entry); release(entry); assert.equal(returned,1);
});
for (const mode of ['foreign', 'missing-custody', 'read-throws']) test(`Host acquisition unwinds ${mode}`, () => {
  let returned=0; const prepared={},entry: PreparationEntry={};
  const moon={clientProgramInstalledManagedPreparationBorrow:()=>ok({}),
    clientProgramPreparationBorrowRead(){if(mode==='read-throws') throw new Error('ReadFailed'); return mode==='foreign'?{}:prepared;},
    clientProgramPreparationBorrowReturn(){returned++;return ok(false);}};
  assert.throws(()=>retain(entry,moon,{},prepared,{},mode!=='missing-custody'));
  assert.equal(returned,1);assert.equal(entry.preparationHostBorrow,undefined);
});
test('Absent holder refuses without creating substitute custody',()=>{
 for(const moon of [{},{clientProgramInstalledManagedPreparationBorrow:()=>ok(undefined),
   clientProgramPreparationBorrowRead(){assert.fail('Absent holder must not be read');},
   clientProgramPreparationBorrowReturn(){assert.fail('Absent holder must not be returned');}}]){
   const entry={};
   assert.throws(()=>retain(entry,moon,{}, {}, {}, false),/PreparationHostCustodyUnavailable/u);
   release(entry);assert.deepEqual(entry,{});
 }
});
