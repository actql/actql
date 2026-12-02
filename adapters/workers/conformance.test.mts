import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {buildConformance} from './build.mjs';
import {createTestRuntime} from './runtime.mjs';
import {runCase, cancellationCase} from './conformance.mjs';
import {ledgerUsageSnapshot, ledgerUsageHasPendingResources} from '../host-common/runtime-core.mjs';
import {ledgerUsageFields, ledgerUsageSpentFields} from '../host-common/ledger-contract.generated.mjs';

type Case = Awaited<ReturnType<typeof runCase>>;
type Wire<Value> = Value extends bigint ? string :
  Value extends object ? {[Key in keyof Value]: Wire<Value[Key]>} : Value;
type Observation = Wire<Case>;
type Ledger = ReturnType<typeof ledgerUsageSnapshot>;
type Cancelled = Wire<Awaited<ReturnType<typeof cancellationCase>>>;

// The test transport serializes exact Int64 values as canonical decimal text.
// Core owns the complete layout and the distinction between spent and pending.
const usageCounts = (usage: unknown) => {
  assert.ok(Array.isArray(usage));
  return usage.map(value => {
    assert.equal(typeof value,'string');
    assert.match(value,/^(?:0|[1-9][0-9]*)$/u);
    return BigInt(value);
  });
};
const noPendingUsage = (usage: unknown) => {
  assert.equal(ledgerUsageHasPendingResources(usageCounts(usage)),false);
};
const settledUsage = ({beforeCloseUsage,finalUsage}: Pick<Observation,'beforeCloseUsage'|'finalUsage'>) => {
  const before = ledgerUsageSnapshot(usageCounts(beforeCloseUsage));
  const after = ledgerUsageSnapshot(usageCounts(finalUsage));
  noPendingUsage(finalUsage);
  for (const field of ledgerUsageSpentFields) {
    const key = field.replace(/_([a-z])/gu,(_,letter: string) => letter.toUpperCase()) as keyof Ledger;
    assert.equal(after[key],before[key],field);
  }
};

test('Worker cleanup observations preserve spent counters and reject every live counter or malformed layout', () => {
  const empty: (number|string)[] = ledgerUsageFields.map(() => '0');
  noPendingUsage(empty);
  for (const [index,{name}] of ledgerUsageFields.entries()) {
    const usage = empty.with(index,'1');
    if ((ledgerUsageSpentFields as readonly string[]).includes(name)) noPendingUsage(usage);
    else assert.throws(() => noPendingUsage(usage));
  }
  for (const usage of [empty.slice(0,-1),[...empty,'0'],empty.with(0,''),
    empty.with(0,'00'),empty.with(0,'-1'),empty.with(0,0),
    empty.with(0,'2147483648'),empty.with(6,'9223372036854775808')]) {
    assert.throws(() => noPendingUsage(usage));
  }
});

test('immediate and pending-preparation cancellation cannot start Local work on Node or workerd', async () => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    for (const waiting of [false,true]) {
      const node = JSON.parse(JSON.stringify(await cancellationCase(waiting),(_,v) => typeof v === 'bigint' ? String(v) : v));
      const response = await runtime.dispatchFetch('http://worker.test/', {
        method:'POST',body:JSON.stringify({action:'cancel-before-dispatch',waiting}),
      });
      const worker = await response.json() as Cancelled;
      assert.deepEqual(worker,node);
      assert.equal(worker.failed,true);
      assert.equal(worker.consumed,0);
      assert.equal(worker.after[1],'0');
      assert.equal(worker.after[2],'0');
      noPendingUsage(worker.after);
      assert.equal(worker.cleanupPending,false);
      assert.equal(worker.prepared,waiting ? 1 : 0);
      assert.equal(worker.finished,waiting ? 2 : 0);
    }
  } finally { await runtime.dispose(); }
});

const cid = (rows: unknown) => 'sha256:' + createHash('sha256').update(JSON.stringify(rows)).digest('hex');
const cases = [
  {input:{rows:[{id:3},{id:1},{id:2}]}, outputs:[[{id:3}], [{id:3},{id:2}], [{id:3}]]},
  {input:{rows:[{id:4},{id:3},{id:4},{id:2}]}, outputs:[[{id:4},{id:3},{id:4}], [{id:4},{id:3},{id:4},{id:2}], [{id:4},{id:3},{id:4}]]},
  {input:{rows:[]}, outputs:[[],[],[]]},
  {input:{rows:[{id:null},{id:3},{id:null},{id:2}], nullable:true}, outputs:[[{id:3}],[{id:3},{id:2}],[{id:3}]]},
];

test('product checker through Local selection execution consumer and recovery agrees on Node and workerd', async t => {
  const bundle = await buildConformance();
  t.diagnostic(`bundled bytes: ${bundle.bytes}; resolved modules: ${Object.keys(bundle.metafile.inputs).length}`);
  let outgoing = 0;
  const runtime = createTestRuntime(bundle.source, {onOutbound: () => outgoing++});
  try {
    for (const {input,outputs} of cases) {
      const node = await runCase(input);
      const response = await runtime.dispatchFetch('http://worker.test/', {method:'POST', body:JSON.stringify(input)});
      assert.equal(response.status,200,await response.clone().text());
      const worker = await response.json() as Observation;
      assert.equal(worker.status, 'completed');
      assert.deepEqual(worker.outputs, outputs.map((rows,i) => ({task:i+1,rows:rows.length,cid:cid(rows)})));
      assert.deepEqual(worker.outputs,(node as Extract<Case,{status: 'completed'}>).outputs);
      assert.deepEqual(worker.executionSites,(node as Extract<Case,{status: 'completed'}>).executionSites);
      assert(worker.executionSites.every(site =>
        site.key === 'in-process-default' && site.generation === 0 &&
        site.runtimeRevision === 'actql-in-process-site/0.1'),
      'standard Workers execution must pass through the shared Site surface');
      assert.equal(worker.released,true);
      settledUsage(worker);
    }
    assert.equal(outgoing,0);
  } finally { await runtime.dispose(); }
});

test('physical hash seeds do not change logical output identity order or ledger accounting', async () => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    const input = {rows:[{id:4},{id:3},{id:4},{id:2}]};
    let baseline;
    for (const hashSeed of [0, 1, -2147483648, 2147483647]) {
      const response = await runtime.dispatchFetch('http://worker.test/', {
        method:'POST',body:JSON.stringify({...input,hashSeed}),
      });
      const worker = await response.json() as Observation;
      assert.equal(worker.status,'completed');
      const observation = {outputs:worker.outputs, usage:worker.usage, finalUsage:worker.finalUsage};
      if (baseline) assert.deepEqual(observation,baseline);
      else baseline = observation;
      assert.deepEqual(worker.outputs, cases[1].outputs.map((rows,i) => ({task:i+1,rows:rows.length,cid:cid(rows)})));
    }
  } finally { await runtime.dispose(); }
});

test('same-isolate Runs retain independent outputs budgets and cancellation', async () => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    for (const failure of [{maxRows:0},{cancel:true},{consumeFailure:true}]) {
      const inputs = [{rows:[{id:3}],...failure},{rows:[{id:4}]}];
      const response = await runtime.dispatchFetch('http://worker.test/',{method:'POST',body:JSON.stringify(inputs)});
      const [failed,success] = await response.json() as [Observation,Observation];
      assert.equal(failed.status,'failed');
      assert.equal(failed.cleanupPending,false);
      assert.equal(failed.released,true);
      assert.equal(success.status,'completed');
      assert.equal(success.outputs[2].cid,cid([{id:4}]));
      settledUsage(failed);
      settledUsage(success);
    }
  } finally { await runtime.dispose(); }
});

test('same-runtime foreign Run dispatch is refused without consuming the rightful task', async () => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {
      method:'POST',body:JSON.stringify({action:'foreign-dispatch'}),
    });
    assert.equal(response.status,200,await response.clone().text());
    assert.deepEqual(await response.json(),[true,true,true,true]);
  } finally { await runtime.dispose(); }
});

test('public checker rejects an undeclared field before Host installation or I/O', async () => {
  const {source} = await buildConformance();
  let outgoing = 0;
  const runtime = createTestRuntime(source, {onOutbound: () => outgoing++});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {
      method:'POST',body:JSON.stringify({action:'invalid-program'}),
    });
    assert.equal(response.status,200,await response.clone().text());
    assert.equal(await response.json(),true);
    assert.equal(outgoing,0);
  } finally { await runtime.dispose(); }
});

test('semantic arithmetic failure row slot and expression span survive the Workers boundary', async () => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    for (const [rows,row] of [[[{id:3},{id:4}],0],[[{id:4},{id:3}],1]] as const) {
      for (const hashSeed of [0,73]) {
        const input = {rows,computeFilter:'10 / (id - 3) > 1',hashSeed};
        const node = await runCase(input);
        const response = await runtime.dispatchFetch('http://worker.test/',{
          method:'POST',body:JSON.stringify(input),
        });
        const worker = await response.json() as Observation;
        assert.equal(worker.status,'failed');
        // Task A, step 0, earliest failing input row, scalar slot 0, division
        // expression byte range [0,13). This expectation is source-authored.
        assert.deepEqual(worker.arithmetic,[1,0,row,0,0,13]);
        assert.deepEqual(worker.arithmetic,(node as Extract<Case,{status: 'failed'}>).arithmetic);
        assert.equal(worker.diagnostic,(node as Extract<Case,{status: 'failed'}>).diagnostic);
        assert.equal(worker.cleanupPending,false);
        settledUsage(worker);
      }
    }
    const response = await runtime.dispatchFetch('http://worker.test/',{
      method:'POST',body:JSON.stringify({rows:[{id:3}],maxRows:0}),
    });
    const failed = await response.json() as Extract<Observation,{status: 'failed'}>;
    assert.equal(failed.diagnostic,'common-input-rows');
    assert.equal(failed.finalUsage[1],'0');
  } finally { await runtime.dispose(); }
});
