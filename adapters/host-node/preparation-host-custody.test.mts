import test from 'node:test';
import assert from 'node:assert/strict';
import {retainDispatchPreparationHost as retain, releaseDispatchPreparationHost as release}
  from './client-dispatch-cleanup.mjs';
import {ledgerUsageSnapshot} from '../host-common/runtime-core.mjs';
import {ledgerUsageFields} from '../host-common/ledger-contract.generated.mjs';
import {loadStrategyPreflightRuntime} from '../host-common/fixtures/strategy-preflight-runtime.fixture.mjs';
import {runInstalledStrategy, StrategyHostError} from '../host-common/strategy.mjs';
import type {StrategyPreflightOwner} from '../host-common/runtime-execution-control.mjs';

type PreparationEntry = Parameters<typeof retain>[0];
type PreparationRuntime = Parameters<typeof retain>[1];
type StrategyCore = Parameters<typeof runInstalledStrategy>[0]['runtime']['core'];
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

async function refusedPreflight(setup: object, holder: object,
  ports: Pick<StrategyCore, 'stop' | 'closeOutputs' | 'usage' | 'preparationUsageIsolated'>) {
  const primary = new Error('original preflight refusal');
  const rejectStrategyPreflight = await loadStrategyPreflightRuntime();
  const noCompute = () => assert.fail('preflight refusal must not start compute');
  let cleanup: StrategyPreflightOwner | undefined;
  let failure: unknown;
  const run = () => runInstalledStrategy({
    setup,
    runtime: {contributions: [], core: {
      ...ports, rejectStrategyPreflight, siteControl: undefined, count: noCompute,
      next: noCompute, taskCapacity: noCompute, completed: noCompute, finished: noCompute,
      explain: noCompute, output: noCompute,
    }},
    publication: {beforeCompute() {throw primary;}},
    cleanup: {preparationHolder: holder, retainPreflightCleanup(owner) {cleanup = owner;}},
  });
  await assert.rejects(run(), error => {failure = error; return true;});
  assert(cleanup);
  return {cleanup, failure, primary, run};
}

for (const isolated of [true, false]) test(`Preflight retained debit requires nominal isolation=${isolated}`, async () => {
  const setup = {}, holder = {};
  const usage = ledgerUsageSnapshot(ledgerUsageFields.map(({name}) => name === 'reserved_retention_bytes' ? 30n : 0n));
  let stopped = false, closed = false;
  const {cleanup, failure, primary, run} = await refusedPreflight(setup, holder, {
    stop(actual) {assert.strictEqual(actual, setup); stopped = true;},
    closeOutputs() {assert(stopped); closed = true;},
    usage: () => usage,
    preparationUsageIsolated(actual, selected) {
      assert(closed);
      assert.strictEqual(actual, setup);
      assert.strictEqual(selected, holder);
      return isolated;
    },
  });
  if (isolated) {
    assert.strictEqual(failure, primary);
    assert.equal(cleanup.cleanupPending(), false);
    await assert.rejects(run(), {code: 'ReleasedStrategy'});
  } else {
    assert(failure instanceof StrategyHostError);
    assert.strictEqual(failure.primaryFailure, primary);
    assert.throws(() => cleanup.close(), /CleanupPending/);
    assert.equal(cleanup.cleanupPending(), true);
    await assert.rejects(run(), {code: 'StrategyAlreadyRunning'});
  }
});

test('Isolation cannot replace physical stop confirmation', async () => {
  const original = new Error('StopUnknown');
  let stops = 0;
  const {cleanup} = await refusedPreflight({}, {}, {
    stop() {stops++; throw original;},
    closeOutputs() {assert.fail('a refused stop cannot close outputs');},
    usage() {return assert.fail('a refused stop cannot observe usage');},
    preparationUsageIsolated() {return assert.fail('isolation cannot replace stop confirmation');},
  });
  assert.throws(() => cleanup.close(), error => error === original);
  assert.equal(stops, 1);
  assert.equal(cleanup.cleanupPending(), true);
});
